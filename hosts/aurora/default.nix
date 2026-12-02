{ inputs, lib, useAuroraLocalHardware, ... }:
let
  localModules = [
    ./local/machine.nix
    ./local/hardware-configuration.nix
    ./local/platform.nix
    ./local/display.nix
    ./local/boot.nix
  ];
  hasLocalModules = builtins.all builtins.pathExists localModules;
in
{
  imports = [
    ../../modules/nixos/docker.nix
    ./boot.nix
    ./machine.nix
    ./features.nix
  ] ++ lib.optionals (useAuroraLocalHardware && hasLocalModules) localModules ++ [
    ../../modules/nixos
    # Keep the classroom packages in their existing merge order.
    ./classroom.nix
    ../../modules/nixos/disk.nix
    inputs.disko.nixosModules.disko
  ];

  assertions = lib.optional useAuroraLocalHardware {
    assertion = hasLocalModules;
    message = "Aurora configuration requires the local modules in hosts/aurora/local/. Restore them and use a path: flake. See docs/multi-host.md.";
  };
}
