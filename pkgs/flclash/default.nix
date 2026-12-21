{ lib
, stdenv
, source
, fetchurl
, dpkg
, autoPatchelfHook
, makeWrapper
, gtk3
, glib
, libayatana-appindicator
, keybinder3
, libx11
, libepoxy
, libsecret
, systemd
, openssl
, libGL
, wayland
, fontconfig
}:
stdenv.mkDerivation {
  pname = "flclash-bin";
  inherit (source) version;
  src = fetchurl source.src;
  nativeBuildInputs = [ dpkg autoPatchelfHook makeWrapper ];
  buildInputs = [
    gtk3
    glib
    libayatana-appindicator
    keybinder3
    libx11
    libepoxy
    libsecret
    systemd
    openssl
    libGL
    wayland
    fontconfig
    stdenv.cc.cc.lib
  ];
  unpackPhase = ''
    runHook preUnpack
    dpkg-deb -x "$src" .
    runHook postUnpack
  '';
  dontBuild = true;
  # The helper embeds the original Core hash; do not strip/patch this static ELF.
  dontStrip = true;
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/opt" "$out/bin" "$out/share"
    cp -r opt/FlClash "$out/opt/"
    # Android-only JNI library is absent from Linux's NativeAssetsManifest.
    # Keeping it would introduce an unused full JVM solely for autoPatchelf.
    rm "$out/opt/FlClash/lib/libdartjni.so"
    cp -r usr/share/. "$out/share/"
    # Keep a single desktop ID matching the Home Manager launcher.
    apps="$out/share/applications"
    if [ -f "$apps/com.follow.clash.desktop" ]; then
      mv "$apps/com.follow.clash.desktop" "$apps/FlClash.desktop"
    fi
    substituteInPlace "$apps/FlClash.desktop" \
      --replace-fail 'Exec=FlClash %U' "Exec=$out/bin/FlClash %U"
    # Flutter 3.50's Wayland subsurface renderer deadlocks when a tiling
    # compositor resizes the window, so launch through Xwayland everywhere
    # (service, desktop entry and CLI). Remove once Flutter 3.50.2+ ships.
    makeWrapper "$out/opt/FlClash/FlClash" "$out/bin/FlClash" \
      --set GDK_BACKEND x11 \
      --prefix LD_LIBRARY_PATH : "$out/opt/FlClash/lib:${lib.makeLibraryPath [ libGL libsecret keybinder3 libayatana-appindicator ]}"
    # Verify the privileged helper will still accept the bundled Core.
    expected=$(sed -n 's/.*"coreSha256":"\([^"]*\)".*/\1/p' "$out/opt/FlClash/manifest.json")
    actual=$(sha256sum "$out/opt/FlClash/FlClashCore" | cut -d ' ' -f 1)
    test "$expected" = "$actual"
    runHook postInstall
  '';
  postFixup = ''
    expected=$(sed -n 's/.*"coreSha256":"\([^"]*\)".*/\1/p' "$out/opt/FlClash/manifest.json")
    actual=$(sha256sum "$out/opt/FlClash/FlClashCore" | cut -d ' ' -f 1)
    test "$expected" = "$actual"
  '';
  meta = {
    description = "FlClash desktop client with its matching Linux TUN helper";
    homepage = "https://github.com/concord-net/FlClash";
    license = lib.licenses.gpl3Plus;
    platforms = [ "x86_64-linux" ];
    mainProgram = "FlClash";
  };
}
