{
  description = "Aurora's minimal Niri desktop";

  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
    # Update selected user applications independently of the system package set.
    nixpkgs-apps.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
    app-sources = {
      url = "github:hecongnan/nixos-config/app-sources";
      flake = false;
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    dms = {
      url = "github:duxlabs-dev/dux-shell/v2.1.2";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Standalone patch, pinned independently from the desktop configuration.
    dms-tray-focus = {
      url = "github:hecongnan/dms-niri-tray-focus/7d86167f9ffb5183c4f367a31913f60969c5df4e";
      flake = false;
    };
    nvim-config = {
      url = "github:hecongnan/nvim-config/e62ab4660fa4a893971ec4c8811f804c9d557ce7";
      flake = false;
    };
    computer-use.url = "github:lihaoze123/niri-computer-use";
    computer-use-patch = {
      url = "github:hecongnan/codex-niri-computer-use-patch/d3f73bf86028b358237ffa989c3002bd4b27cda9";
      flake = false;
    };
    uu-remote-linux = {
      url = "github:VallierDev/uu-remote-linux/v0.2.72";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  nixConfig = {
    extra-substituters = [ "https://niri-computer-use.cachix.org" ];
    extra-trusted-public-keys = [ "niri-computer-use.cachix.org-1:K5LGfljid+PkRn02OLbwsmngqBCoLkbDi9hRMCnsOTg=" ];
  };

  outputs = { self, nixpkgs, ... }@inputs:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; config.allowUnfree = true; };
      host = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { inherit inputs; useAuroraLocalHardware = true; };
        modules = [ ./hosts/aurora ];
      };
      laptop = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { inherit inputs; };
        modules = [ ./hosts/laptop inputs.uu-remote-linux.nixosModules.default ];
      };
      preview = host.extendModules {
        specialArgs.useAuroraLocalHardware = false;
        modules = [ ./tests/preview.nix ];
      };
      partitionTestHost = host.extendModules {
        specialArgs.useAuroraLocalHardware = false;
        modules = [{
          my.machine = {
            installationReady = true;
            diskDevice = nixpkgs.lib.mkForce "/dev/vdb";
            efiDevice = nixpkgs.lib.mkForce "/dev/vdb9";
            rootDevice = nixpkgs.lib.mkForce "/dev/vdb10";
          };
        }];
      };
    in
    {
      nixosConfigurations.aurora = host;
      nixosConfigurations.laptop = laptop;
      # Only for --vm-test; never install this entry on a real target.
      nixosConfigurations.aurora-preview = preview;
      packages.${system}.flclash = pkgs.callPackage ./pkgs/flclash {
        source = (nixpkgs.lib.importJSON "${inputs.app-sources}/sources.json").flclash;
      };
      checks.${system} = (import ./pkgs/applications.nix {
        appPkgs = import inputs.nixpkgs-apps { inherit system; config.allowUnfree = true; };
        sources = nixpkgs.lib.importJSON "${inputs.app-sources}/sources.json";
      }) // {
        codex-cli = pkgs.callPackage ./pkgs/codex-cli {
          source = (nixpkgs.lib.importJSON "${inputs.app-sources}/sources.json").codex-cli;
        };
        codex-cli-layout = import ./tests/codex-cli-layout.nix { inherit pkgs; source = (nixpkgs.lib.importJSON "${inputs.app-sources}/sources.json").codex-cli; };
        scratchpad = pkgs.runCommand "scratchpad-check" {
          nativeBuildInputs = [ pkgs.python3 ];
        } ''
          mkdir -p assets/scripts tests
          cp ${./assets/scripts/scratchpad.py} assets/scripts/scratchpad.py
          cp ${./tests/test-scratchpad.py} tests/test-scratchpad.py
          cp ${./tests/test_scratchpad.py} tests/test_scratchpad.py
          cp ${./tests/test_auto_workspaces.py} tests/test_auto_workspaces.py
          python3 tests/test-scratchpad.py
          touch "$out"
        '';
        desktop-state = pkgs.runCommand "desktop-state-check" {
          nativeBuildInputs = [ pkgs.python3 ];
        } ''
          python3 ${./tests/desktop-state.py} ${./assets/scripts/seed-desktop-state.py} ${./assets/desktop-state}
          touch "$out"
        '';

        flclash-loader = import ./tests/flclash-loader.nix {
          inherit pkgs;
          flclash = self.packages.${system}.flclash;
        };
        desktop = preview.config.system.build.toplevel;
        disko = preview.config.system.build.diskoScript;
        installation = preview.config.system.build.installTest;
        partition-safety = import ./tests/partition-safety.nix {
          inherit pkgs;
          diskoScript = partitionTestHost.config.system.build.diskoScript;
        };
      };
      formatter.${system} = pkgs.nixpkgs-fmt;
    };
}
