# CachyOS-signed systemd-boot plus the CachyOS EAC CA to enrol in the firmware's db.
{
  lib,
  fetchurl,
  stdenvNoCC,
  zstd,
  loaderSource, # nvfetcher: systemd-boot-cachyos-signed
  keySource, # nvfetcher: cachyos-eac-signing-key
}:

let
  # The mirror drops superseded versions; CachyOS's archive keeps them.
  fetch =
    src:
    fetchurl {
      urls = src.urls ++ map (u: "https://archive.cachyos.org/archive/cachyos/${baseNameOf u}") src.urls;
      hash = src.outputHash;
    };
in
stdenvNoCC.mkDerivation {
  pname = "cachyos-eac-boot";
  version = loaderSource.version;

  srcs = [
    (fetch loaderSource.src)
    (fetch keySource.src)
  ];

  nativeBuildInputs = [ zstd ];

  unpackPhase = ''
    runHook preUnpack
    for s in $srcs; do
      tar --zstd -xf $s --wildcards 'usr/lib/systemd/boot/efi/*' 'usr/share/cachyos-eac/*' 2>/dev/null || true
    done
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall
    install -Dm0644 usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed $out/systemd-bootx64.efi
    install -Dm0644 -t $out usr/share/cachyos-eac/cachyos-eac-ca.der usr/share/cachyos-eac/cachyos-eac-ca.crt
    runHook postInstall
  '';

  # Leave the signed PE binary byte-identical.
  dontFixup = true;

  meta = {
    description = "CachyOS-signed systemd-boot and EAC CA certificate (prebuilt)";
    homepage = "https://wiki.cachyos.org/configuration/easy_anti_cheat/";
    license = lib.licenses.lgpl21Plus;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryFirmware ];
  };
}
