# PROTOTYPE. Boots NixOS on CachyOS's prebuilt, signed EAC kernel so the system can meet
# Easy Anti-Cheat Linux v2's signed-boot requirements. See README "EAC (CachyOS kernel)".
{
  config,
  lib,
  options,
  pkgs,
  ...
}:

let
  cfg = config.boot.eac-cachyos;

  eacBoot = pkgs.callPackage ../pkgs/linux-cachyos-eac/boot.nix { };
  # makeOverridable, not callPackage: NixOS overrides the kernel with features/kernelPatches.
  eacKernel = lib.makeOverridable (import ../pkgs/linux-cachyos-eac) {
    inherit (pkgs)
      fetchurl
      kmod
      lib
      runCommand
      stdenv
      stdenvNoCC
      zstd
      ;
  };
  eacKernelPackages = pkgs.linuxPackagesFor eacKernel;

  esp = config.boot.loader.efi.efiSysMountPoint;
  espDir = "${esp}/EFI/cachyos-eac";
  loaderPath = ''\EFI\cachyos-eac\systemd-bootx64.efi'';

  hasMesaGit = options ? drivers && options.drivers ? mesa-git;
  is32Bit = pkgs.stdenv.hostPlatform.isx86_64;

  # Verbatim from CachyOS's eac-setup, minus lsm= (set through security.lsm below).
  eacKernelParams = [
    "lockdown=integrity"
    "iommu.passthrough=0"
    "intel_iommu=on"
    "module.sig_enforce=1"
    "sysctl.kernel.kexec_load_disabled=1"
  ];

  # Runs after NixOS's own systemd-boot install; never fails the rebuild.
  installBootChain = ''
    (
      set -eu
      export PATH=${
        lib.makeBinPath [
          pkgs.coreutils
          pkgs.diffutils
          pkgs.efibootmgr
          pkgs.gnugrep
          pkgs.gnused
          pkgs.util-linux
        ]
      }:$PATH

      for f in systemd-bootx64.efi cachyos-eac-ca.der; do
        cmp -s ${eacBoot}/$f ${espDir}/$f || install -Dm0644 ${eacBoot}/$f ${espDir}/$f
      done

      ${lib.optionalString (cfg.firmwareEntry.enable && config.boot.loader.efi.canTouchEfiVariables) ''
        label=${lib.escapeShellArg cfg.firmwareEntry.label}
        bootnum() { efibootmgr | sed -n "s/^Boot\([0-9A-Fa-f]\{4\}\)\*\? $label.*/\1/p" | head -n1; }

        if [ -z "$(bootnum)" ]; then
          part=$(findmnt -no SOURCE ${esp})
          efibootmgr --quiet --create-only \
            --disk "/dev/$(lsblk -no PKNAME "$part")" --part "$(lsblk -no PARTN "$part")" \
            --label "$label" --loader '${loaderPath}'
        fi

        # First in BootOrder when the EAC kernel is the default, absent from it otherwise
        # (BootNext, used by eac-reboot, does not need the entry in BootOrder).
        num=$(bootnum)
        order=$(efibootmgr | sed -n 's/^BootOrder: //p')
        rest=$(echo "$order" | tr ',' '\n' | grep -vix "$num" | paste -sd, || true)
        want=${if cfg.defaultEntry then ''"$num''${rest:+,$rest}"'' else ''"$rest"''}
        if [ -n "$want" ] && [ "$want" != "$order" ]; then
          efibootmgr --quiet --bootorder "$want"
        fi
      ''}
    ) || echo "eac-cachyos: could not install the signed boot chain; the EAC entry will not be compliant" >&2
  '';

  # One-shot boot into the EAC entry of the running generation through the signed loader.
  eacReboot = pkgs.writeShellApplication {
    name = "eac-reboot";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.efibootmgr
      pkgs.gnugrep
      pkgs.gnused
      pkgs.systemd
    ];
    text = ''
      [ "$(id -u)" = 0 ] || { echo "eac-reboot: run as root" >&2; exit 1; }

      spec=$(realpath -e /run/current-system/specialisation/eac 2>/dev/null) || {
        echo "eac-reboot: the running system has no 'eac' specialisation (already booted into it?)" >&2
        exit 1
      }
      entry=$(grep -lF "init=$spec/init" ${esp}/loader/entries/*.conf | head -n1)
      [ -n "$entry" ] || { echo "eac-reboot: no boot entry for $spec" >&2; exit 1; }

      label=${lib.escapeShellArg cfg.firmwareEntry.label}
      num=$(efibootmgr | sed -n "s/^Boot\([0-9A-Fa-f]\{4\}\)\*\? $label.*/\1/p" | head -n1)
      [ -n "$num" ] || { echo "eac-reboot: firmware entry '$label' not found" >&2; exit 1; }

      efibootmgr --quiet --bootnext "$num"
      bootctl set-oneshot "$(basename "$entry")"
      systemctl reboot
    '';
  };
in
{
  options.boot.eac-cachyos = {
    enable = lib.mkEnableOption "booting CachyOS's signed kernel for Easy Anti-Cheat Linux v2 (prototype)";

    defaultEntry = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Make the EAC kernel the default boot entry, started through the signed loader.
        When false, the EAC kernel is the `eac` specialisation and is booted on demand
        with `eac-reboot`.
      '';
    };

    nixKernelEntry = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Keep a boot entry for the kernel from `boot.kernelPackages`. With
        `defaultEntry = true` it becomes the `nix-kernel` specialisation; set this to
        false to run the EAC kernel only. Must stay true when `defaultEntry` is false.
      '';
    };

    stableMesa = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Use nixpkgs' Mesa on the EAC entry even if `drivers.mesa-git` is enabled.
        By default the EAC entry keeps whatever Mesa the rest of the system uses.
      '';
    };

    firmwareEntry = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Register a firmware boot entry for the signed loader (needs `boot.loader.efi.canTouchEfiVariables`).";
      };
      label = lib.mkOption {
        type = lib.types.str;
        default = "NixOS EAC (CachyOS signed)";
        description = "Label of the firmware boot entry.";
      };
    };

    active = lib.mkOption {
      type = lib.types.bool;
      internal = true;
      description = "Whether this system closure runs the EAC kernel. Set by the module.";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = pkgs.stdenv.hostPlatform.system == "x86_64-linux";
            message = "boot.eac-cachyos: CachyOS only ships the signed kernel for x86_64-linux.";
          }
          {
            assertion = config.boot.loader.systemd-boot.enable;
            message = "boot.eac-cachyos: only boot.loader.systemd-boot is supported (the signed loader is systemd-boot and reuses its entries).";
          }
          {
            assertion = cfg.defaultEntry || cfg.nixKernelEntry;
            message = "boot.eac-cachyos: nixKernelEntry = false only makes sense with defaultEntry = true.";
          }
        ];

        boot.eac-cachyos.active = lib.mkDefault cfg.defaultEntry;

        boot.loader.systemd-boot.extraInstallCommands = lib.mkAfter installBootChain;

        # sbctl enrols the CA from here: `sbctl enroll-keys --microsoft --firmware-builtin --custom`.
        systemd.tmpfiles.rules = [
          "d /var/lib/sbctl/keys/custom/db 0755 root root -"
          "L+ /var/lib/sbctl/keys/custom/db/cachyos-eac-ca.der - - - - ${eacBoot}/cachyos-eac-ca.der"
        ];

        environment.systemPackages = [ pkgs.sbctl ] ++ lib.optional (!cfg.defaultEntry) eacReboot;

        warnings =
          lib.optional (cfg.firmwareEntry.enable && !config.boot.loader.efi.canTouchEfiVariables)
            "boot.eac-cachyos: boot.loader.efi.canTouchEfiVariables is off, so no firmware entry is created; add one for ${loaderPath} by hand.";
      }

      (lib.mkIf (!cfg.defaultEntry) {
        specialisation.eac.configuration = {
          boot.eac-cachyos.active = true;
          system.nixos.tags = [ "eac" ];
        };
      })

      (lib.mkIf (cfg.defaultEntry && cfg.nixKernelEntry) {
        specialisation.nix-kernel.configuration = {
          boot.eac-cachyos.active = false;
          system.nixos.tags = [ "nix-kernel" ];
        };
      })

      (lib.mkIf cfg.active {
        boot.kernelPackages = lib.mkForce eacKernelPackages;
        boot.kernelParams = eacKernelParams;
        security.lsm = lib.mkForce [
          "landlock"
          "lockdown"
          "yama"
          "integrity"
          "bpf"
        ];

        # module.sig_enforce rejects anything not signed by CachyOS, so locally built
        # modules are left out here instead of failing at load time.
        system.modulesTree = lib.mkForce [ eacKernel ];
        # NixOS's default initrd module list names a few modules CachyOS builds in or omits.
        boot.initrd.allowMissingModules = true;

        warnings = lib.optional (config.boot.extraModulePackages != [ ]) ''
          boot.eac-cachyos: ${toString (lib.length config.boot.extraModulePackages)} package(s) in boot.extraModulePackages are left out of the EAC entry (only CachyOS-signed modules load there).
        '';
      })

      (lib.mkIf (cfg.active && cfg.stableMesa) (
        lib.mkMerge [
          (lib.optionalAttrs hasMesaGit { drivers.mesa-git.enable = lib.mkForce false; })
          {
            hardware.graphics = {
              package = lib.mkForce pkgs.mesa;
              package32 = lib.mkIf is32Bit (lib.mkForce pkgs.pkgsi686Linux.mesa);
            };
          }
        ]
      ))
    ]
  );
}
