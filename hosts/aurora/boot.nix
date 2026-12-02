{ lib, ... }:
{
  imports = [ ./boreal-grub ];

  boot.loader = {
    systemd-boot.enable = lib.mkForce false;
    efi.canTouchEfiVariables = true;
    timeout = lib.mkForce 5;
    grub = {
      enable = true;
      efiSupport = true;
      device = "nodev";
      configurationLimit = 3;
      timeoutStyle = lib.mkForce "menu";
    };
  };
}
