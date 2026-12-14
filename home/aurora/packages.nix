# Return the package list to keep its original position in Home Manager merging.
{ lib, pkgs, appPkgs, osConfig }:
let
  inherit (appPkgs) antigravity-hub fastfetch google-chrome gpu-screen-recorder microsoft-edge neovim;
  agy = pkgs.antigravity-cli.overrideAttrs (previous: {
    nativeBuildInputs = previous.nativeBuildInputs ++ [ pkgs.makeWrapper ];
    postFixup = (previous.postFixup or "") + ''
      wrapProgram "$out/bin/agy" --set AGY_CLI_DISABLE_AUTO_UPDATE true
    '';
  });
in
with pkgs; [
  microsoft-edge nautilus file-roller loupe papers gnome-text-editor
  zip unzip p7zip
  agy antigravity-hub
  # Imported from the existing user profile, using the same locked Nixpkgs.
  # Native package priorities match the profile (notably LibreOffice and Neovim).
  btop fastfetch ffmpeg google-chrome gpu-screen-recorder
  imagemagick img2pdf libreoffice neovim nodejs
  qq scrcpy tesseract vim vlc wechat-uos
  wf-recorder wireshark wpsoffice zbar
  (import ../../pkgs/nvim-system-tools { inherit pkgs; })
] ++ lib.optionals osConfig.my.features.terminalTools.enable [
  yazi fzf ripgrep fd bat eza
]
