{ config, lib, inputs, pkgs, ... }:
{
  imports = [ inputs.computer-use.nixosModules.default ];

  config = lib.mkIf config.my.features.computerUse.enable {
    programs.codexComputerUse = {
      enable = true;
      users = [ config.my.machine.username ];
      package = import "${inputs.computer-use-patch}/background-launch.nix" {
        inherit pkgs;
        desktop = inputs.computer-use.packages.${pkgs.stdenv.hostPlatform.system}.codex-desktop;
      };
    };

    nix.settings = {
      extra-substituters = [ "https://niri-computer-use.cachix.org" ];
      extra-trusted-public-keys = [ "niri-computer-use.cachix.org-1:K5LGfljid+PkRn02OLbwsmngqBCoLkbDi9hRMCnsOTg=" ];
    };
  };
}
