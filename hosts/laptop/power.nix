{ config, lib, pkgs, ... }:
let
  user = config.my.machine.username;
  # Reuse the shared receiver reader, keeping the scheduling change laptop-only.
  batteryReader = pkgs.runCommand "laptop-mouse-battery.sh" {
    nativeBuildInputs = [ pkgs.patch pkgs.shellcheck ];
  } ''
    cp ${../../assets/mouse-battery/read-logitech-battery.sh} read-logitech-battery.sh
    chmod u+w read-logitech-battery.sh
    patch --batch --fuzz=0 read-logitech-battery.sh < ${./mouse-battery.patch}
    substituteInPlace read-logitech-battery.sh --replace-fail '@solaar@' '${lib.getExe pkgs.solaar}'
    shellcheck read-logitech-battery.sh
    cp read-logitech-battery.sh "$out"
  '';
  health = pkgs.writeShellApplication {
    name = "laptop-health";
    runtimeInputs = [ pkgs.coreutils pkgs.gnugrep pkgs.iw pkgs.smartmontools ];
    text = builtins.readFile ./laptop-health.sh;
  };
in
{
  # Compressed swap in RAM. Power Profiles Daemon is shared.
  zramSwap.enable = true;
  environment.systemPackages = [ health ];

  # Override only the local 15-second timeout. Keep the visible dual-boot menu.
  boot.loader.timeout = lib.mkForce 5;

  # Keep docker.socket and the normal network ordering when Docker is requested.
  virtualisation.docker.enableOnBoot = false;

  # The activation-only D-Bus session ends before gvfsd-fuse can finish starting.
  systemd.services."home-manager-${user}".environment.GIO_USE_VFS = "local";

  # Apply to the internal WLAN only. Explicit connection settings still win.
  # A drop-in avoids restarting NetworkManager and the active tunnel on switch.
  environment.etc."NetworkManager/conf.d/90-laptop-wifi.conf".text = ''
    [connection-laptop-wifi]
    match-device=interface-name:wlp14s0
    wifi.powersave=2
  '';

  # The DMS bootstrap seeds only absent files. Manage just these two via HM.
  home-manager.users.${user}.xdg.configFile = {
    "niri/dms/outputs.kdl".text = ''
      output "eDP-1" {
          mode "1920x1080@144.003"
      }
    '';
    "dms/plugins/mouseBattery/read-logitech-battery.sh".source = batteryReader;
  };
}
