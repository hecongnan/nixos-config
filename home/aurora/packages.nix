# Return the package list to keep its original position in Home Manager merging.
{ lib, pkgs, appPkgs, osConfig }:
let
  inherit (appPkgs) fastfetch google-chrome gpu-screen-recorder neovim wechat;
  # These releases are newer than the versions in the locked application package set.
  edge = appPkgs.microsoft-edge.overrideAttrs (final: _: {
    version = "159.0.4402.55";
    src = appPkgs.fetchurl {
      url = "https://packages.microsoft.com/repos/edge/pool/main/m/microsoft-edge-stable/microsoft-edge-stable_${final.version}-1_amd64.deb";
      hash = "sha256-h5XOYLgSW12cjYqaLodVP5/ukj3oIx/y6sui9CPyFLs=";
    };
  });
  agy = appPkgs.antigravity-cli.overrideAttrs (previous: {
    passthru = previous.passthru // {
      sources = {
        version = "1.5.31";
        platforms.x86_64-linux = {
          glibc = {
            url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.31-6137101020954624/linux-x64/cli_linux_x64.tar.gz";
            hash = "sha512-A5G0EwIpuhrAOS+eLI5pnp+JG836I+j5a3pqmWnLGEGYG+PkKJV2OeHFPMRoEIkfHbgpol7PLk1Qn0qPSLEljg==";
          };
          musl = {
            url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.31-6137101020954624/linux-x64-musl/cli_linux_x64_musl.tar.gz";
            hash = "sha512-lJovUqyHUfxInWOIW6sxEBSZPSWfgeZxOKB4FHlTDdEwK6AD/2h4bgq/Xksnr7KQPUUlhAtB/fVZV8n1QyBAFA==";
          };
        };
      };
    };
    nativeBuildInputs = previous.nativeBuildInputs ++ [ appPkgs.makeWrapper ];
    postFixup = (previous.postFixup or "") + ''
      wrapProgram "$out/bin/agy" --set AGY_CLI_DISABLE_AUTO_UPDATE true
    '';
  });
  antigravityHub = appPkgs.antigravity-hub.overrideAttrs (final: previous: {
    version = "2.40.0";
    passthru = previous.passthru // { buildId = "5902526466359296"; };
    src = appPkgs.fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-hub/${final.version}-${final.passthru.buildId}/linux-x64/Antigravity.tar.gz";
      hash = "sha256-iCzApTnHA6fFaK99V5dctm5Jd98ZhDqQsAWIKf62hmo=";
    };
  });
  qq = appPkgs.qq.overrideAttrs (previous: {
    passthru = previous.passthru // {
      sources = previous.passthru.sources // {
        x86_64-linux = {
          version = "3.2.36-2026-12-02";
          src = {
            url = "https://qqdl.gtimg.cn/qqfile/QQNTV2/9.9.38/release/94678ac2/QQ_3.2.36_261202_amd64_01.deb";
            hash = "sha256-opS/qGqhxmBzSgYTAe4/45szSdcHzSf3u68Ms9ZiHsk=";
          };
        };
      };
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
