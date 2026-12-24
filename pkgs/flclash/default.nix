{ lib
, stdenv
, source
, fetchurl
, dpkg
, autoPatchelfHook
, makeWrapper
, python3
, gtk3
, glib
, gsettings-desktop-schemas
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
  nativeBuildInputs = [ dpkg autoPatchelfHook makeWrapper python3 ];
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
  # The helper embeds the original Core hash; patch the binary first, then sync
  # that hash into the helper and manifest before the final verification.
  dontAutoPatchelf = true;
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
      --set GSETTINGS_SCHEMA_DIR "${glib.getSchemaPath gsettings-desktop-schemas}" \
      --prefix PATH : "${lib.makeBinPath [ glib ]}" \
      --prefix LD_LIBRARY_PATH : "$out/opt/FlClash/lib:${lib.makeLibraryPath [ libGL libsecret keybinder3 libayatana-appindicator ]}"
    # Verify the privileged helper will still accept the bundled Core.
    expected=$(sed -n 's/.*"coreSha256":"\([^"]*\)".*/\1/p' "$out/opt/FlClash/manifest.json")
    actual=$(sha256sum "$out/opt/FlClash/FlClashCore" | cut -d ' ' -f 1)
    test "$expected" = "$actual"
    runHook postInstall
  '';
  postFixup = ''
    autoPatchelf -- "$out"
    # autoPatchelf rewrites ELF files, so the upstream Core hash no longer
    # matches. Update both verifiers (Helper binary and manifest.json) to the
    # patched Core before checking that the deployed files agree.
    python3 - "$out/opt/FlClash" <<'PY'
import hashlib
import json
from pathlib import Path
import sys

root = Path(sys.argv[1])
core = root / "FlClashCore"
helper = root / "FlClashHelperService"
manifest_path = root / "manifest.json"
manifest = json.loads(manifest_path.read_text())
expected = manifest["coreSha256"]
actual = hashlib.sha256(core.read_bytes()).hexdigest()
if expected != actual:
    data = helper.read_bytes()
    old = expected.encode()
    new = actual.encode()
    if data.count(old) != 1:
        raise SystemExit("FlClashHelperService must embed the original Core SHA256 once")
    helper.write_bytes(data.replace(old, new))
    manifest["coreSha256"] = actual
    manifest_path.write_text(json.dumps(manifest, separators=(",", ":")) + "\n")
expected = json.loads(manifest_path.read_text())["coreSha256"]
actual = hashlib.sha256(core.read_bytes()).hexdigest()
if expected != actual:
    raise SystemExit(f"Core SHA256 mismatch: manifest {expected}, Core {actual}")
if helper.read_bytes().count(actual.encode()) != 1:
    raise SystemExit("FlClashHelperService does not embed the deployed Core SHA256")
PY
  '';
  meta = {
    description = "FlClash desktop client with its matching Linux TUN helper";
    homepage = "https://github.com/concord-net/FlClash";
    license = lib.licenses.gpl3Plus;
    platforms = [ "x86_64-linux" ];
    mainProgram = "FlClash";
  };
}
