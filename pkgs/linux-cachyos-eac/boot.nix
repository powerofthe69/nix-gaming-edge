# CachyOS-signed systemd-boot plus the CachyOS EAC CA to enrol in the firmware's db.
{
  lib,
  fetchurl,
  stdenvNoCC,
  zstd,
}:

let
  sources = import ./sources.nix;
in
stdenvNoCC.mkDerivation {
  pname = "cachyos-eac-boot";
  version = sources.systemd-boot.version;

  srcs = [
    (fetchurl sources.systemd-boot.src)
    (fetchurl sources.signing-key.src)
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
