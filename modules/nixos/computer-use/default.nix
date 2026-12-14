{ config, lib, inputs, ... }:
{
  imports = [ inputs.computer-use.nixosModules.default ];

  config = lib.mkIf config.my.features.computerUse.enable {
    programs.codexComputerUse = {
      enable = true;
      users = [ config.my.machine.username ];
    };

    nix.settings = {
      extra-substituters = [ "https://niri-computer-use.cachix.org" ];
      extra-trusted-public-keys = [ "niri-computer-use.cachix.org-1:K5LGfljid+PkRn02OLbwsmngqBCoLkbDi9hRMCnsOTg=" ];
    };
  };
}
