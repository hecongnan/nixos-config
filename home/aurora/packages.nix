# Return the package list to keep its original position in Home Manager merging.
{ lib, pkgs, appPkgs, inputs, osConfig }:
let
  inherit (appPkgs) fastfetch google-chrome gpu-screen-recorder neovim wechat;
  sources = lib.importJSON "${inputs.app-sources}/sources.json";
  edge = appPkgs.microsoft-edge.overrideAttrs (_: {
    inherit (sources.edge) version;
    src = appPkgs.fetchurl sources.edge.src;
  });
  agy = appPkgs.antigravity-cli.overrideAttrs (previous: {
    passthru = previous.passthru // { sources = sources.antigravity-cli; };
    nativeBuildInputs = previous.nativeBuildInputs ++ [ appPkgs.makeWrapper ];
    postFixup = (previous.postFixup or "") + ''
      wrapProgram "$out/bin/agy" --set AGY_CLI_DISABLE_AUTO_UPDATE true
    '';
  });
  antigravityHub = appPkgs.antigravity-hub.overrideAttrs (previous: {
    inherit (sources.antigravity-hub) version;
    passthru = previous.passthru // { inherit (sources.antigravity-hub) buildId; };
    src = appPkgs.fetchurl sources.antigravity-hub.src;
  });
  qq = appPkgs.qq.overrideAttrs (previous: {
    passthru = previous.passthru // {
      sources = previous.passthru.sources // { x86_64-linux = sources.qq; };
    };
  });
in
with pkgs; [
  edge nautilus file-roller loupe papers gnome-text-editor
  zip unzip p7zip
  agy antigravityHub
  # Imported from the existing user profile, using the same locked Nixpkgs.
  # Native package priorities match the profile (notably LibreOffice and Neovim).
  btop fastfetch ffmpeg google-chrome gpu-screen-recorder
  imagemagick img2pdf libreoffice neovim nodejs
  qq scrcpy tesseract vim vlc wechat
  wf-recorder wireshark wpsoffice zbar
  (import ../../pkgs/nvim-system-tools { inherit pkgs; })
] ++ lib.optionals osConfig.my.features.terminalTools.enable [
  yazi fzf ripgrep fd bat eza
]
