# Return the package list to keep its original position in Home Manager merging.
{ lib, pkgs, appPkgs, inputs, osConfig }:
let
  inherit (appPkgs) fastfetch google-chrome gpu-screen-recorder neovim wechat;
  inherit (import ../../pkgs/applications.nix {
    inherit appPkgs;
    sources = lib.importJSON "${inputs.app-sources}/sources.json";
  }) edge antigravity-cli antigravity-hub qq;
in
with pkgs; [
  edge nautilus file-roller loupe papers gnome-text-editor
  zip unzip p7zip
  antigravity-cli antigravity-hub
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
