{
  directx-headers-src,
  libdrm-src,
  mesa-src,
  pkgs,
  wayland-src,
  wayland-protocols-src,
}:

let
  lib = pkgs.lib;

  # Meson package cache for mesa's crates.io wraps, mirroring nixpkgs (mesa/default.nix).
  rustDeps = lib.importJSON ./wraps.json;
  packageCache = pkgs.runCommand "mesa-git-rust-package-cache" { } (
    "mkdir -p $out\n"
    + lib.concatMapStringsSep "\n" (
      dep:
      "ln -s ${
        pkgs.fetchCrate {
          inherit (dep) pname version hash;
          unpack = false;
        }
      } $out/${dep.pname}-${dep.version}.tar.gz"
    ) rustDeps
    + "\n"
  );

  # Get short commit hash for versioning
  # wayland's rev is a standard release number
  directxHeadersVersion = lib.removePrefix "v" (directx-headers-src.rev or "unknown");
  mesaVersion = builtins.substring 0 7 (mesa-src.rev or "unknown");
  libdrmVersion = builtins.substring 0 7 (libdrm-src.rev or "unknown");
  waylandVersion = wayland-src.rev or "unknown";
  waylandProtocolsVersion = builtins.substring 0 7 (wayland-protocols-src.rev or "unknown");

  # Build libdrm-git AND libdrm32-git
  gitLibdrm =
    {
      is32bit ? false,
    }:
    let
      basePkgs = if is32bit then pkgs.pkgsi686Linux else pkgs;
    in
    basePkgs.libdrm.overrideAttrs (old: {
      pname = "libdrm-git";
      version = "${libdrmVersion}";
      src = libdrm-src;

      # Private SONAMEs (libdrm.so.2 -> libdrm_git.so.2) so mesa-git can never collide with a stable
      # libdrm on LD_LIBRARY_PATH; the libdrm.so dev symlinks stay so pkg-config -ldrm still links.
      postFixup = (old.postFixup or "") + ''
        cd "$out/lib"

        find . -maxdepth 1 -type l -name 'libdrm*' -delete

        for f in libdrm*.so.*; do
          [ -f "$f" ] || continue

          old_soname=$(patchelf --print-soname "$f")
          stem=''${old_soname%%.so.*}
          abi=''${old_soname#*.so.}
          new_soname="''${stem}_git.so.''${abi}"
          new_file="''${stem}_git.so.''${f#''${stem}.so.}"

          patchelf --set-soname "$new_soname" "$f"
          mv "$f" "$new_file"

          ln -s "$new_file" "$new_soname"      # runtime lookup
          ln -s "$new_file" "''${stem}.so"     # link-time lookup
        done

        for outName in $(getAllOutputNames); do
          d=''${!outName}
          [ -d "$d" ] || continue
          while IFS= read -r f; do
            for n in $(patchelf --print-needed "$f" 2>/dev/null || true); do
              case "$n" in
                *_git.so.*) continue ;;
                libdrm.so.* | libdrm_*.so.*) ;;
                *) continue ;;
              esac
              stem=''${n%%.so.*}
              abi=''${n#*.so.}
              patchelf --replace-needed "$n" "''${stem}_git.so.''${abi}" "$f"
            done
          done < <(find "$d" -type f)
        done

        # Fail to build if any library still wants the stock SONAMEs.
        for f in "$out"/lib/libdrm*_git.so.*; do
          if patchelf --print-needed "$f" | grep '^libdrm' | grep -qv '_git\.so\.'; then
            echo "libdrm-git: $f still needs a stock libdrm SONAME" >&2
            exit 1
          fi
        done
      '';
    });

  libdrm-git = gitLibdrm { is32bit = false; };
  libdrm32-git = gitLibdrm { is32bit = true; };

  # Bump wayland and wayland-scanner to the latest release
  wayland-scanner-latest = pkgs.wayland-scanner.overrideAttrs (old: {
    pname = "wayland-scanner-latest";
    version = "${waylandVersion}";
    src = wayland-src;
  });

  # withDocumentation = false: 1.25.0 wires docs through mdbook, which we don't need.
  wayland-latest =
    (pkgs.wayland.override {
      withDocumentation = false;
    }).overrideAttrs
      (old: {
        pname = "wayland-latest";
        version = "${waylandVersion}";
        src = wayland-src;
        nativeBuildInputs = map (
          x: if (x.pname or x.name or "") == "wayland-scanner" then wayland-scanner-latest else x
        ) (old.nativeBuildInputs or [ ]);
      });

  # Overlay so downstream packages transparently see the bumped pair.
  latestPkgs = pkgs.extend (
    final: prev: {
      wayland = wayland-latest;
      wayland-scanner = wayland-scanner-latest;
    }
  );

  # Build wayland-protocols-git
  wayland-protocols-git =
    latestPkgs.wayland-protocols.overrideAttrs
      (old: {
        pname = "wayland-protocols-git";
        version = "${waylandProtocolsVersion}";
        src = wayland-protocols-src;
      });

  makeMesa =
    {
      is32bit ? false,
    }:
    let
      # 64-bit picks up the bumped wayland via latestPkgs
      basePkgs = if is32bit then pkgs.pkgsi686Linux else latestPkgs;
      gitLibdrm = if is32bit then libdrm32-git else libdrm-git;
      # mesa's d3d12 driver requires newer DirectX-Headers than nixpkgs ships; follow mesa's wrap pin.
      directx-headers-latest = basePkgs.directx-headers.overrideAttrs (old: {
        version = "${directxHeadersVersion}";
        src = directx-headers-src;
      });
      # bindgen 0.73.2 emits opaque types for size_t in builtins (fwrite) with clang 23; fixed after release.
      # Only patches 0.73.2, remove once nixpkgs is past it. https://github.com/rust-lang/rust-bindgen/issues/3509
      rust-bindgen-fixed = basePkgs.rust-bindgen.override {
        rust-bindgen-unwrapped = basePkgs.rust-bindgen-unwrapped.overrideAttrs (old: {
          patches =
            (old.patches or [ ])
            ++ lib.optional (old.version == "0.73.2") (
              pkgs.fetchpatch {
                name = "bindgen-clang23-predefined-sugar.patch";
                url = "https://github.com/rust-lang/rust-bindgen/commit/cbf5c0148d00373d3d6db73bc4f7e50260f66800.patch";
                hash = "sha256-SM6mAzZtcfyxg7V32CK78nEOWqlY25ueQwLJKLdV2iM=";
              }
            );
        });
      };
      # "all" minus earthqaic_experimental (Qualcomm Cloud AI): needs flatc + a Hexagon clang.
      gallium64 = lib.concatStringsSep "," [
        "asahi"
        "crocus"
        "d3d12"
        "ethosu"
        "etnaviv"
        "freedreno"
        "i915"
        "iris"
        "lima"
        "llvmpipe"
        "nouveau"
        "panfrost"
        "r300"
        "r600"
        "radeonsi"
        "rocket"
        "softpipe"
        "svga"
        "tegra"
        "v3d"
        "vc4"
        "virgl"
        "zink"
      ];
    in
    # Pin codegen to python 3.13: python 3.14 uses ~40 MB more RSS per interpreter
    # which has been causing OOMs on my Actions runners.
    (basePkgs.mesa.override {
      python3Packages = basePkgs.python313Packages;
      rust-bindgen = rust-bindgen-fixed;
    }).overrideAttrs (old: {
      pname = "mesa-git";
      version = "${mesaVersion}";
      src = mesa-src;

      # Apply nixpkgs' patches ourselves, skipping backports that mesa main already contains.
      patches = [ ];
      prePatch = (old.prePatch or "") + ''
        for p in ${lib.escapeShellArgs (map (p: "${p}") (old.patches or [ ]))}; do
          if patch -p1 -R -f -s --fuzz=0 --dry-run < "$p" > /dev/null; then
            echo "skipping $p: already in mesa main"
          else
            echo "applying $p"
            patch -p1 -f < "$p"
          fi
        done
      '';

      env = (old.env or { }) // {
        MESON_PACKAGE_CACHE_DIR = packageCache;
      };

      # Remove spirv2dxil and opencl 32bit
      outputs =
        let
          base = lib.remove "spirv2dxil" (old.outputs or [ "out" ]);
        in
        if is32bit then lib.remove "opencl" base else base;

      # Filter on `pname` (not `name`): `name` is `${pname}-${version}` and grabs the wrong libdrm
      buildInputs =
        (lib.filter (
          x:
          let
            pname = x.pname or x.name or "";
          in
          pname != "directx-headers" && pname != "libdrm" && pname != "mesa-libgbm"
        ) old.buildInputs)
        ++ [
          directx-headers-latest
          pkgs.libdisplay-info
          gitLibdrm
        ];

      nativeBuildInputs =
        (
          if is32bit then
            (lib.filter (
              x:
              let
                pname = x.pname or x.name or "";
              in
              pname != "mesa"
            ) old.nativeBuildInputs)
            ++ [ mesa-git ]
          else
            old.nativeBuildInputs
        )
        ++ [
          wayland-protocols-git
        ];

      # Remove spirv2dxil and opencl (32-bit) from postInstall too
      postInstall =
        let
          base =
            builtins.replaceStrings
              [
                "mkdir -p $spirv2dxil"
                "moveToOutput bin/spirv2dxil $spirv2dxil"
                "moveToOutput \"lib/libspirv_to_dxil*\" $spirv2dxil"
              ]
              [ "" "" "" ]
              (old.postInstall or "");
        in
        if is32bit then
          builtins.replaceStrings
            [
              ''moveToOutput "lib/lib*OpenCL*" $opencl''
              "mkdir -p $opencl/etc/OpenCL/vendors/"
              "echo $opencl/lib/libRusticlOpenCL.so > $opencl/etc/OpenCL/vendors/rusticl.icd"
            ]
            [ "" "" "" ]
            base
        else
          base;

      # Replace deprecation and strip opencl (32-bit) from patchelf
      postFixup =
        let
          base =
            builtins.replaceStrings [ "--replace '\"libVkLayer_'" ] [ "--replace-fail '\"libVkLayer_'" ]
              (old.postFixup or "");
        in
        if is32bit then
          builtins.replaceStrings [ " $opencl/lib/libRusticlOpenCL.so" ] [ "" ] base
        else
          base;

      mesonFlags =
        # Filter out flags we want to override from the original
        (builtins.filter (
          flag:
          !(lib.hasPrefix "-Damdgpu-virtio=" flag)
          && !(lib.hasPrefix "-Dgallium-drivers=" flag)
          && !(lib.hasPrefix "-Dvulkan-drivers=" flag)
          && !(lib.hasPrefix "-Dvulkan-layers=" flag)
          && !(lib.hasPrefix "-Dgallium-rusticl=" flag)
          && !(lib.hasPrefix "-Dteflon=" flag)
        ) (old.mesonFlags or [ ]))
        ++ [
          # amd-options replaced amdgpu-virtio/amd-use-llvm
          "-Damd-options=use-llvm,virtio"
          "-Dplatforms=x11,wayland"
          "-Dgallium-drivers=${if is32bit then "radeonsi,zink,llvmpipe,iris" else gallium64}"
          "-Dvulkan-drivers=amd,intel,nouveau${if is32bit then "" else ",swrast"}"
          "-Dvulkan-layers=device-select,overlay"
          "-Dteflon=true"
          "-Dgallium-extra-hud=true"
          "-Dvideo-codecs=all"
          "-Dinstall-mesa-clc=true"
          "-Dinstall-precomp-compiler=true"
          "-Dgallium-mediafoundation=disabled"
          "-Dandroid-libbacktrace=disabled"
          "-Dmicrosoft-clc=disabled"
          "-Dlibgbm-external=false"
          "-Dspirv-to-dxil=false"
        ]
        ++ (
          if is32bit then
            [
              "-Dgallium-rusticl=false"
            ]
          else
            [
              "-Dgallium-rusticl=true"
              "-Dgallium-rusticl-enable-drivers=auto"
              "-Dintel-rt=enabled"
            ]
        );

      # Inject git version to driver name
      postPatch = (old.postPatch or "") + ''
        BASE_VERSION=$(cat VERSION | tr -d '\n')
        NEW_VERSION="$BASE_VERSION (git-${mesaVersion})"
        echo "$NEW_VERSION" > VERSION
      '';
    });

  mesa-git = makeMesa { is32bit = false; };
  mesa32-git = makeMesa { is32bit = true; };

in
{
  inherit
    libdrm-git
    libdrm32-git
    mesa-git
    mesa32-git
    mesaVersion
    wayland-protocols-git
    ;
}
