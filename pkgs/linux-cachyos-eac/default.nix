# CachyOS's prebuilt, CachyOS-signed EAC kernel, repackaged as a NixOS kernel.
# Nothing is rebuilt, stripped or patched: the signatures are the whole point.
{
  lib,
  fetchurl,
  kmod,
  runCommand,
  stdenv,
  stdenvNoCC,
  zstd,
  # NixOS calls kernel.override with these; accepted and ignored where they cannot apply
  # to a binary. Import with lib.makeOverridable, not callPackage (pkgs.kernelPatches clashes).
  features ? { },
  kernelPatches ? [ ],
  randstructSeed ? "",
}:

let
  sources = (import ./sources.nix).kernel;
  inherit (sources) version modDirVersion;

  # No kernel .config ships in the package, so answer only what NixOS asks at eval time.
  known = {
    EFI_STUB = "y";
    IA32_EMULATION = "y";
    MODULES = "y";
    MODULE_SIG = "y";
  };
  config = rec {
    isSet = attr: known ? ${attr};
    getValue = attr: known.${attr} or null;
    isYes = attr: getValue attr == "y";
    isNo = attr: getValue attr == "n";
    isModule = attr: getValue attr == "m";
    isEnabled = attr: isYes attr || isModule attr;
    isDisabled = attr: !(isSet attr) || isNo attr;
  };

  configfile =
    runCommand "linux-cachyos-eac-config-${version}"
      {
        src = fetchurl sources.headers;
        nativeBuildInputs = [ zstd ];
      }
      ''
        tar --zstd -xOf $src usr/lib/modules/${modDirVersion}/build/.config > $out
      '';
in
stdenvNoCC.mkDerivation {
  pname = "linux-cachyos-eac";
  inherit version;

  src = fetchurl sources.src;

  nativeBuildInputs = [
    kmod
    zstd
  ];

  unpackPhase = ''
    runHook preUnpack
    tar --zstd -xf $src usr/lib/modules/${modDirVersion}
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib/modules
    mv usr/lib/modules/${modDirVersion} $out/lib/modules/
    mv $out/lib/modules/${modDirVersion}/vmlinuz $out/bzImage
    depmod -b $out ${modDirVersion}
    runHook postInstall
  '';

  # Any fixup would invalidate the kernel and module signatures.
  dontFixup = true;

  passthru = {
    inherit
      config
      configfile
      modDirVersion
      stdenv
      version
      ;
    target = "bzImage";
    buildDTBs = false;
    kernelOlder = lib.versionOlder version;
    kernelAtLeast = lib.versionAtLeast version;
    # Having `features` also makes NixOS skip its system.requiredKernelConfig assertions.
    features = {
      efiBootStub = true;
      ia32Emulation = true;
    }
    // features;
    isHardened = false;
    isLibre = false;
    isZen = false;
  };

  meta = {
    description = "CachyOS's signed kernel for Easy Anti-Cheat Linux v2 (prebuilt)";
    homepage = "https://wiki.cachyos.org/configuration/easy_anti_cheat/";
    license = lib.licenses.gpl2Only;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
