# Boots NixOS on CachyOS's prebuilt, signed EAC kernel to meet EACv2's boot requirements.
{
  config,
  lib,
  options,
  pkgs,
  ...
}:

let
  cfg = config.boot.eac-cachyos;

  eacPkgs = import ../pkgs/linux-cachyos-eac/packages.nix { inherit pkgs; };
  eacBoot = eacPkgs.cachyos-eac-boot;
  eacKernel = eacPkgs.linux-cachyos-eac;
  eacKernelPackages = pkgs.linuxPackagesFor eacKernel;
  eacService = eacPkgs.easyanticheat-eos;

  esp = config.boot.loader.efi.efiSysMountPoint;
  espDir = "${esp}/EFI/cachyos-eac";
  loaderPath = ''\EFI\cachyos-eac\systemd-bootx64.efi'';

  hasMesaGit = options ? drivers && options.drivers ? mesa-git;
  is32Bit = pkgs.stdenv.hostPlatform.isx86_64;

  # Verbatim from CachyOS's eac-setup, minus lsm (set through security.lsm below).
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

      ${lib.optionalString cfg.replaceLoaders ''
        # Every firmware entry then starts the signed loader, whatever order the firmware picks.
        for dst in ${esp}/EFI/systemd/systemd-bootx64.efi ${esp}/EFI/BOOT/BOOTX64.EFI; do
          cmp -s ${eacBoot}/systemd-bootx64.efi "$dst" || install -Dm0644 ${eacBoot}/systemd-bootx64.efi "$dst"
        done
      ''}

      ${lib.optionalString (cfg.firmwareEntry.enable && config.boot.loader.efi.canTouchEfiVariables) ''
        label=${lib.escapeShellArg cfg.firmwareEntry.label}
        bootnum() { efibootmgr | sed -n "s/^Boot\([0-9A-Fa-f]\{4\}\)\*\? $label.*/\1/p" | head -n1; }

        if [ -z "$(bootnum)" ]; then
          part=$(findmnt -no SOURCE ${esp})
          efibootmgr --quiet --create-only \
            --disk "/dev/$(lsblk -no PKNAME "$part")" --part "$(lsblk -no PARTN "$part")" \
            --label "$label" --loader '${loaderPath}'
        fi

        # First in BootOrder when the EAC kernel is the default, last otherwise
        num=$(bootnum)
        order=$(efibootmgr | sed -n 's/^BootOrder: //p')
        rest=$(echo "$order" | tr ',' '\n' | grep -vix "$num" | paste -sd, || true)
        want=${if cfg.defaultEntry then ''"$num''${rest:+,$rest}"'' else ''"''${rest:+$rest,}$num"''}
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

      # Already inside the eac specialisation (e.g. picked from the unsigned loader's menu):
      # it has no nested specialisation, so re-enter the booted system through the signed loader.
      spec=$(realpath -e /run/current-system/specialisation/eac 2>/dev/null) \
        || spec=$(sed -n 's|.*\binit=\(/nix/store/[^ ]*-eac-[^ /]*\)/init.*|\1|p' /proc/cmdline)
      [ -n "$spec" ] || { echo "eac-reboot: the running system has no 'eac' specialisation" >&2; exit 1; }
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
    enable = lib.mkEnableOption "booting CachyOS's signed kernel for Easy Anti-Cheat Linux v2 (experimental)";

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

    replaceLoaders = lib.mkOption {
      type = lib.types.bool;
      default = cfg.defaultEntry;
      defaultText = lib.literalExpression "config.boot.eac-cachyos.defaultEntry";
      description = ''
        Also install the signed loader over NixOS's own systemd-boot and the fallback
        `EFI/BOOT/BOOTX64.EFI`. An enforcing firmware otherwise reports a Secure Boot violation
        for each unsigned loader it tries before reaching the signed one.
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

    service = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Run Epic's Easy Anti-Cheat service (unfree, prebuilt, runs as root, socket-activated
          when a protected game starts) on the EAC entry. Units mirror the ones Epic's installer writes.
        '';
      };
      users = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "alice" ];
        description = "Users allowed to connect to the service (Epic's `authorizeuser`), re-applied every boot.";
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

      (lib.mkIf (cfg.active && cfg.service.enable) {
        environment.systemPackages = [ eacService ];

        systemd.sockets.easyanticheat_eos = {
          description = "Easy Anti-Cheat (Epic Online Services) socket";
          wantedBy = [ "sockets.target" ];
          socketConfig.ListenSequentialPacket = "@easyanticheat_eos";
        };

        systemd.services.easyanticheat_eos = {
          description = "Easy Anti-Cheat (Epic Online Services)";
          requires = [ "easyanticheat_eos.socket" ];
          environment.EAC_MODE_SERVICE = "1";
          startLimitIntervalSec = 10;
          startLimitBurst = 20;
          serviceConfig = {
            ExecStart = lib.getExe eacService;
            Type = "notify";
            NotifyAccess = "main";
            NonBlocking = true;
            TimeoutStartSec = 10;
            StateDirectory = "easyanticheat_eos";
          };
        };

        # State may not persist (impermanence), so authorise on every boot.
        systemd.services.easyanticheat-eos-authorize = lib.mkIf (cfg.service.users != [ ]) {
          description = "Authorise users for Easy Anti-Cheat";
          wantedBy = [ "multi-user.target" ];
          before = [ "easyanticheat_eos.service" ];
          path = [ pkgs.coreutils ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            StateDirectory = "easyanticheat_eos";
          };
          script = lib.concatMapStringsSep "\n" (
            u: "${lib.getExe eacService} authorizeuser --uid=$(id -u ${lib.escapeShellArg u})"
          ) cfg.service.users;
        };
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
