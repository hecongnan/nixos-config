{ config, lib, pkgs, inputs, ... }:
let
  package = inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.flclash;
  initialPreferences = (pkgs.formats.json { }).generate "flclash-initial-preferences.json" {
    "flutter.config" = builtins.toJSON {
      appSettingProps = {
        # FlClash 0.9.5 cannot map its window when it starts hidden on
        # niri/Wayland, so start visibly until that is fixed upstream.
        silentLaunch = false;
        autoLaunch = false;
        autoCheckUpdate = false;
      };
    };
  };
  initialize = pkgs.writeShellApplication {
    name = "initialize-aurora-flclash";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      directory=${lib.escapeShellArg "${config.xdg.dataHome}/com.follow.clash"}
      install -d -m 700 "$directory"
      if [ ! -e "$directory/shared_preferences.json" ]; then
        install -m 600 ${initialPreferences} "$directory/shared_preferences.json"
      fi
    '';
  };
  # Show the running window, or start the service when there is none. Starting
  # the binary directly would create a second instance that fights over the core.
  openFlclash = pkgs.writeShellApplication {
    name = "flclash-open";
    runtimeInputs = [ pkgs.jq pkgs.niri pkgs.systemd ];
    text = ''
      id=$(niri msg -j windows | jq -r '
        first(.[] | select(((.app_id // "") | ascii_downcase) | endswith("follow.clash")) | .id)
        // empty
      ') || id=
      if [ -n "$id" ]; then
        exec niri msg action focus-window --id "$id"
      fi
      if systemctl --user is-active --quiet flclash.service; then
        # Running but hidden (close to tray): recreate the window.
        exec systemctl --user restart --no-block flclash.service
      fi
      exec systemctl --user start --no-block flclash.service
    '';
  };
in
{
  home.packages = [ package openFlclash ];
  xdg.desktopEntries.FlClash = {
    name = "FlClash";
    genericName = "FlClash";
    icon = "FlClash";
    exec = "${lib.getExe openFlclash} %U";
    categories = [ "Network" ];
    mimeType = [
      "x-scheme-handler/clash"
      "x-scheme-handler/clashmeta"
      "x-scheme-handler/flclash"
    ];
    startupNotify = true;
    settings.StartupWMClass = "com.follow.clash";
  };
  home.activation.initializeFlclash = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${lib.getExe initialize}
  '';
  # Let Home Manager own startup; leave the app's autoLaunch setting disabled.
  systemd.user.services.flclash = {
    Unit = {
      Description = "FlClash desktop client";
      After = [ "graphical-session.target" "dms.service" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStartPre = lib.getExe initialize;
      ExecStart = "${package}/bin/FlClash";
      # Flutter 3.50 on Wayland deadlocks in the GTK subsurface renderer when
      # a tiling compositor resizes the window (FlClash 0.9.5 / niri). The
      # X11 backend via Xwayland is unaffected until upstream ships the fix.
      Environment = [ "GDK_BACKEND=x11" ];
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
