# The EAC Linux v2 package set, shared by the flake outputs and the eac-cachyos module.
{
  pkgs,
  nvSources ? pkgs.callPackage ../../_sources/generated.nix { },
}:

{
  # makeOverridable, not callPackage: NixOS overrides the kernel with features/kernelPatches,
  # and callPackage would fill kernelPatches from pkgs.kernelPatches.
  linux-cachyos-eac = pkgs.lib.makeOverridable (import ./default.nix) {
    inherit (pkgs)
      fetchurl
      kmod
      lib
      runCommand
      stdenv
      stdenvNoCC
      zstd
      ;
    source = nvSources.linux-cachyos-eac;
    headersSource = nvSources.linux-cachyos-eac-headers;
  };

  cachyos-eac-boot = pkgs.callPackage ./boot.nix {
    loaderSource = nvSources.systemd-boot-cachyos-signed;
    keySource = nvSources.cachyos-eac-signing-key;
  };

  easyanticheat-eos = pkgs.callPackage ../easyanticheat-eos {
    source = nvSources.easyanticheat-eos;
  };
}
