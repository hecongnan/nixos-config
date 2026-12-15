{ config, lib, pkgs, ... }:
let
  localModules = [
    ./local/boot.nix
    ./local/hardware-configuration.nix
    ./local/machine.nix
  ];
  hasLocalModules = builtins.all builtins.pathExists localModules;
in
{
  imports = [
    ../../modules/nixos/docker.nix
  ] ++ lib.optionals hasLocalModules localModules ++ [
    ./gpu.nix
    ./power.nix
    ../../modules/nixos
  ];

  assertions = [
    {
      assertion = hasLocalModules;
      message = "Laptop configuration requires hosts/laptop/local/{boot,hardware-configuration,machine}.nix. Use a path: flake so Nix can read the Git-ignored modules. See docs/multi-host.md.";
    }
  ];

  my.machine.hostName = lib.mkDefault "laptop";

  my.features = {
    bluetooth.enable = true;
    graphicalBoot.enable = true;
    computerUse.enable = true;
  };

  home-manager.users.${config.my.machine.username} = {
    xdg.configFile."kitty/kitty.conf".enable = false;
    xdg.configFile."kitty/laptop-appearance.conf".enable = false;
  };

  # The local file and its assets stay on the EFI partition between rebuilds.
  boot.loader.grub.extraConfig = lib.mkAfter ''
    if [ -f "''${prefix}/local-appearance/appearance.cfg" ]; then
      source "''${prefix}/local-appearance/appearance.cfg"
    fi
  '';

  # The local greetd override uses the system Python interpreter.
  environment.systemPackages = [ pkgs.python3 ];

  services.uu-remote-linux = {
    enable = true;
    settings.UU_DESKTOP_BACKEND = "wayland";
  };
  systemd.user.services.uuremote-native.unitConfig.ConditionEnvironment = "WAYLAND_DISPLAY";
}
