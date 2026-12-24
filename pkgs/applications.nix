{ appPkgs, sources }:
{
  edge = appPkgs.microsoft-edge.overrideAttrs (_: {
    inherit (sources.edge) version;
    src = appPkgs.fetchurl sources.edge.src;
  });
  antigravity-cli = appPkgs.antigravity-cli.overrideAttrs (previous: {
    passthru = previous.passthru // { sources = sources.antigravity-cli; };
    nativeBuildInputs = previous.nativeBuildInputs ++ [ appPkgs.makeWrapper ];
    postFixup = (previous.postFixup or "") + ''
      wrapProgram "$out/bin/agy" --set AGY_CLI_DISABLE_AUTO_UPDATE true
    '';
  });
  antigravity-hub = appPkgs.antigravity-hub.overrideAttrs (previous: {
    inherit (sources.antigravity-hub) version;
    passthru = previous.passthru // { inherit (sources.antigravity-hub) buildId; };
    src = appPkgs.fetchurl sources.antigravity-hub.src;
    # The nixpkgs wrapper expects the old executable name. Hub 2.43 renamed it.
    postInstall = (previous.postInstall or "") + ''
      dir="$out/share/antigravity"
      if [ ! -e "$dir/antigravity" ] && [ -x "$dir/antigravity-app" ]; then
        ln -s antigravity-app "$dir/antigravity"
      fi
      test -x "$dir/antigravity"
    '';
  });
  qq = appPkgs.qq.overrideAttrs (previous: {
    passthru = previous.passthru // {
      sources = previous.passthru.sources // { x86_64-linux = sources.qq; };
    };
  });
}
