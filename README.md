# A Nix user repository providing the 'essential' bleeding-edge packages like mesa-git and proton-cachyos alongside a collection of random, 'niche' gaming packages such as pokemmo, vintagestory (latest), and more to come.

**Before Building:**

Most packages here (mesa-git, proton-cachyos, etc.) are pre-built and served from a binary cache. If you don't wire it up, your first build will compile everything from source. You can either pass it ad-hoc on a single rebuild:

```bash
sudo nixos-rebuild boot --flake .#<hostname> \
  --option substituters "https://nix-cache.tokidoki.dev/tokidoki" \
  --option trusted-public-keys "tokidoki:MD4VWt3kK8Fmz3jkiGoNRJIW31/QAm7l1Dcgz2Xa4hk="
```

Or, you can add it declaratively to your NixOS config so every rebuild uses it automatically (shown in the `nix.settings` block in the example below)

**Background:**

After Chaotic-Nyx archived themselves in the middle of December 2025, I decided to step up and host my own flake for installing proton-cachyos into Steam, mostly for personal reasons. Since getting an itch for it, I've created a few flakes (one of my most important being the mesa-git module) and it's been getting a little unwieldy managing all the flakes in separate repositories. This repository is meant to rein it all in and allow me a single point of management. The existing repositories will be archived sometime soon, but their contents have already been migrated here.

**What all is included in this repo?**

The largest ones that most will probably want to use are:

- `proton-cachyos` (or its "optimized" variants): to install proton-cachyos into Steam and keep updated automatically

- `mesa-git`: a module to install the latest Mesa drivers compiled straight from the official Gitlab. Options: `withStableFallback` (boot entry with stable Mesa, default `true`) and `enableCache` (adds the binary cache, default `true`). The old `drivers.mesa-git.cacheCleanup` / `steamOrphanCleanup` paths still work but are deprecated.

- `mesa-cache-cleanup` (`services.mesa-cache-cleanup`): purges Mesa shader caches (including Steam's `shadercache` dirs) whenever the tracked Mesa version changes. Works with any Mesa - `mesa-git`, stock nixpkgs, or your own build.

  - `enable` : defaults to `false`
  
  - `package` : the Mesa package whose version is tracked - defaults to `config.hardware.graphics.package` (i.e. `mesa-git` when that module is enabled)
  
  - `cacheDirs` : glob patterns for Mesa shader cache directories ( under `~/.cache` ) to purge on version updates
  
    - Default List: `[ "mesa_shader_cache*" "radv_builtin_shaders*" "vulkan" "*GPUCache" ]`

- `steam-cleanup` (`services.steam-cleanup`): Steam-library housekeeping, independent of the graphics driver.

  - `protonCache` : purges DXVK / VKD3D / engine caches when the tracked Proton version changes
  
    - `enable` : defaults to `false`
    
    - `package` : the Proton package whose version is tracked ( required when enabled, e.g. `pkgs.proton-cachyos` )
    
    - `cacheDirs` : glob patterns for shader cache directories that might be found within Proton's prefixes ( under `steamapps/compatdata` )
    
      - Default List: `[ "DerivedDataCache" "D3DSCache" "*ShaderCache" "GLCache" ]`
    
    - `cacheFiles` : glob patterns for Proton cache files found within the games' installation directories ( under `steamapps/common` )
    
      - Default List: `[ "*.dxvk-cache" "vkd3d-proton.cache*" "vulkan_pso_cache*" "shader*.cache" ]`
    
  - `orphans` : purges folders that were left behind by Steam when uninstalling games ( checks against `libraryfolders.vdf` )
  
    - `enable` : defaults to `false`
    
    - `protectedFolders` : folders that should not be purged - this has sane defaults, but if you wish to keep specific game folders that may have mods within from being purged, then all should be declared
    
      - Default List: `[ "Steam Controller Configs" "Proton*" "SteamLinuxRuntime*" "Steamworks Shared" ]`

Other packages that were mostly for me:

- `discord` (and `vencord`): this installs stable Discord with a nightly build of Vencord injected. I started maintaining this myself after the 0.121 Discord update broke Vencord and the nixpkgs version lagged behind upstream's fix. Pulled directly from the official Discord tarball and the Vencord git repo. Also built for `aarch64-darwin` from the official macOS distro, so the Mac and Linux pins never drift.

- `linux-cachyos-eac`, `cachyos-eac-boot` and `easyanticheat-eos`: CachyOS's prebuilt signed kernel and loader and Epic's Easy Anti-Cheat service, repackaged unmodified for the `eac-cachyos` module (see "EAC (CachyOS kernel)" below). They are not meant to be installed on their own.

- `epic-games-launcher`: this installs the official Epic Games Launcher (the new Tauri-based EGLv2 preview) from Epic's native Linux AppImage inside its own FHSenv. Like Steam, the packaged AppImage only seeds a copy in `~/.local/share/epic-games-launcher`, which the launcher then self-updates. Like `steam.override`, it takes `extraPkgs` and `extraEnv` for things the launched games should see, e.g. `epic-games-launcher.override { extraPkgs = p: [ p.mangohud ]; extraEnv.MANGOHUD = true; }`.

- `fluxer-desktop` (stable) and `fluxer-desktop-canary`: these install the official prebuilt Fluxer desktop clients from upstream. Fluxer is an alternative chat service to Discord that can be self-hosted. I intend to use it over Discord when the refactor is complete. Also built for `aarch64-darwin` from the upstream `.app` zip. Each tracks its own upstream release feed.

- `hytale` or `hytale-launcher`: this installs the official Hytale launcher inside its own FHSenv. As of now, it's a static version of the launcher, because it self-updates

- `modengine3` or `me3`: this installs me3, a framework for modding and instrumenting FROMSOFTWARE games (Elden Ring, Dark Souls, etc.). Tracks the upstream releases.

- `opengoal-launcher`: this installs the official OpenGOAL launcher (Jak and Daxter native port) inside its own FHSenv, since the launcher downloads arbitrary versions of the tooling.

- `pokemmo`: this installs PokeMMO differently than the nixpkgs version, which piggybacked off of `pokemmo-installer`. This grabs the client directly from the official website, which I believe is more "nix"-esque since it's straight from the source.

- `pseudoregalia-rando`: this installs the latest release of the pseudoregalia randomizer mod. Niche.

- `vintagestory`: this installs the latest release of Vintage Story, even unstable release candidates. Those that don't want to use the unstable channel at all can use the official nixpkgs version instead.

**NixOS Installation:**

proton-cachyos is **only** intended to be installed using the `extraCompatPackages` option for the Steam program, similar to the proton-ge-bin package from the official Nixpkgs repository. I have not tested this otherwise. If anyone tries it and manages to get it working, please let me know or submit a PR with instructions or changes to facilitate it.

Each provided package or package set (if multiple variations) has its own overlay if someone prefers, for example, the Nixpkgs maintained versions of PokeMMO or Vintage Story and does not wish to replace them. These overlays follow a common declaration scheme:

- nix-gaming-edge.overlays.mesa-git
- nix-gaming-edge.overlays.proton-cachyos
- etc.

The default module bundles everything; the others can be imported individually:

- nix-gaming-edge.nixosModules.default (mesa-git + mesa-cache-cleanup + steam-cleanup)
- nix-gaming-edge.nixosModules.mesa-git (the driver only)
- nix-gaming-edge.nixosModules.mesa-cache-cleanup
- nix-gaming-edge.nixosModules.steam-cleanup

Here is a minimal representation of what your configuration might look like:

```nix
# flake.nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nix-gaming-edge = {
      url = "github:powerofthe69/nix-gaming-edge";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, nix-gaming-edge, ... }: {
    nixosConfigurations.your-hostname = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ./configuration.nix
        nix-gaming-edge.nixosModules.default
        # nix-gaming-edge.nixosModules.mesa-git
        ({ pkgs, ... }: { # destructure module args by 'importing' pkgs - only needed when defining a protonPackage
          nix.settings = { # set the binary cache declaratively - optional
            substituters = [ "https://nix-cache.tokidoki.dev/tokidoki" ];
            trusted-public-keys = [ "tokidoki:MD4VWt3kK8Fmz3jkiGoNRJIW31/QAm7l1Dcgz2Xa4hk=" ];
          };

          nixpkgs.overlays = [
            nix-gaming-edge.overlays.default
            # nix-gaming-edge.overlays.mesa-git
            # nix-gaming-edge.overlays.proton-cachyos
            # nix-gaming-edge.overlays.vintagestory
            # etc.  
          ];
          
          drivers.mesa-git.enable = true;

          services.mesa-cache-cleanup = { # tracks hardware.graphics.package, so this works without mesa-git too
            enable = true;
            cacheDirs = [ # optional - default lists pre-configured
              "mesa_shader_cache*"
              "radv_builtin_shaders*"
              # etc.
            ];
          };

          services.steam-cleanup = {
            protonCache = { # Proton / engine caches are only cleaned when this is enabled with a package to track
              enable = true;
              package = pkgs.proton-cachyos; # or variation
              
              cacheFiles = [ # optional - default lists pre-configured
                "vkd3d-proton.cache*"
                "shader*.cache"
                # etc.
              ];
            
              cacheDirs = [ # optional - default lists pre-configured
                "*ShaderCache*"
                "D3DSCache*"
                # etc.
              ];
            };
            orphans = {
              enable = true;
              protectedFolders = [ # folders to not treat as orphans for deletion ( optional, pre-configured with smart defaults )
                "Proton*"
                "Steam Controller Configs"
                # etc.
              ];
            };
          };
          
          environment.systemPackages = with pkgs; [ # or per-user equivalent
            (discord.override {
              withVencord = true; # latest Vencord build managed in here
            })
            fluxer-desktop
            hytale
            opengoal-launcher
            pokemmo
            pseudoregalia-rando
            vintagestory
          ];
        
          hardware.steam-hardware.enable = true; # controller / Steam Deck input udev rules
          programs.steam = {
            # package = pkgs.millennium-steam
            enable = true;
            extraCompatPackages = with pkgs; [
              proton-cachyos
              # proton-cachyos-x86_64-v3
            ];
          };
        })
      ];
    };
  };
}
```

**Setting up modengine3 ( me3 ):**

`modengine3` needs two things to actually be usable from Steam: the `me3` binary has to live inside Steam's FHS sandbox so games can exec it, and me3 has to be able to find a Proton install to launch the game under. The latter comes for free: `extraCompatPackages` populates `STEAM_EXTRA_COMPAT_TOOLS_PATHS`, and me3 discovers tools from that variable by the internal name in each tool's `compatibilitytool.vdf` (e.g. `Proton CachyOS`):

```nix
{ pkgs, ... }:

{
  programs.steam = {
    enable = true;
    extraCompatPackages = with pkgs; [
      proton-cachyos # or whichever variant
    ];
    package = pkgs.steam.override {
      extraPkgs = fpkgs: [ pkgs.modengine3 ];
    };
  };
}
```

## Epic Games Launcher module

`nixosModules.epic-games-launcher` installs the launcher the way `programs.steam` does, with one place for the
environment and packages its games should see. Epic's launcher has no per-game environment setting and runs
Proton directly (no Steam runtime), so this is where Proton, DXVK and Wine variables and Vulkan layers go.

```nix
{
  imports = [ nix-gaming-edge.nixosModules.epic-games-launcher ];

  programs.epic-games-launcher = {
    enable = true;
    extraEnv = {
      MANGOHUD = true;
      PROTON_ENABLE_WAYLAND = true;
    };
    extraPackages = [ pkgs.mangohud ];
  };
}
```

The Proton build itself is chosen and downloaded by the launcher (GE-Proton, into
`~/.local/share/com.epicgames.eglv2/compat/runtime`); it cannot be pointed at a Nix-packaged Proton.

## EAC (CachyOS kernel) — experimental

`nixosModules.eac-cachyos` boots NixOS on CachyOS's prebuilt, CachyOS-signed `linux-cachyos-eac` kernel through
their signed systemd-boot, which is what Easy Anti-Cheat Linux v2 checks for. Nothing is rebuilt: the kernel, its
modules and the loader are fetched from CachyOS and installed byte-identical.

```nix
{
  imports = [ nix-gaming-edge.nixosModules.eac-cachyos ];

  boot.eac-cachyos = {
    enable = true;
    # false (default): EAC kernel is the `eac` specialisation; boot it once with `sudo eac-reboot`.
    # true: EAC kernel is the default entry and the signed loader goes first in the firmware boot order.
    defaultEntry = false;
    # With defaultEntry = true: keep the regular kernel as the `nix-kernel` specialisation, or drop it.
    nixKernelEntry = true;
    # Use nixpkgs' Mesa on the EAC entry instead of mesa-git (default: same Mesa as the rest of the system).
    stableMesa = false;
    # Put the signed loader at every loader path too, so an enforcing firmware never tries an
    # unsigned one first (default: same as defaultEntry).
    replaceLoaders = true;
    # Epic's EAC service (unfree, runs as root), only on the EAC entry.
    service.enable = true;
    service.users = [ "alice" ];
  };
}
```

### Firmware setup (once, by hand)

EAC checks which certificate the firmware used to verify the boot, so two things must be true:

1. **The CachyOS EAC CA is in the firmware's `db`.** After the first rebuild the certificate is at
   `EFI/cachyos-eac/cachyos-eac-ca.der` on the ESP. Either append it to `db` from the firmware's Secure Boot key
   management page (keeps the factory keys; this is what was tested), or enrol it with sbctl from Setup Mode:
   `sbctl create-keys && sbctl enroll-keys --microsoft --firmware-builtin --custom` (the module links the
   certificate into `/var/lib/sbctl/keys/custom/db/`).
2. **The firmware actually enforces Secure Boot.** Some boards report Secure Boot as enabled but still start
   unverified files; EAC then fails with "This system's boot keys are not among them". On MSI boards set
   *Secure Boot Preset* to *Maximum Security* (or *Image Execution Policy* to *Deny Execute*).

Once the firmware enforces, an unsigned NixOS loader and kernel no longer boot. Either make the EAC kernel the
default (`defaultEntry = true`, optionally `nixKernelEntry = false`) or sign the regular boot chain yourself.

Boot the EAC entry through the firmware entry "NixOS EAC (CachyOS signed)": `sudo eac-reboot` does that once, or
it is the default with `defaultEntry = true`. Picking the `eac` entry from the regular, unsigned loader's menu
boots the right kernel but is not a compliant boot.

To check a boot, the firmware must have recorded the CA as a verifier:
`sudo tpm2_eventlog /sys/kernel/security/tpm0/binary_bios_measurements | grep -c EV_EFI_VARIABLE_AUTHORITY`
(from `tpm2-tools`) should be non-zero, and `cat /sys/kernel/security/lockdown` should show `[integrity]`.

### Running a game

Enable `service.enable` and list your user in `service.users`. Epic's launcher runs the Windows build through
Proton and talks to the host service; the `epic-games-launcher` package from this flake has what that needs.

### Limits

- systemd-boot only (no lanzaboote yet).
- `boot.extraModulePackages` are left out of the EAC entry (only CachyOS-signed modules load).
- Hibernation and kexec are blocked by lockdown.
- Tested on one machine (AMD, MSI X870E), to the Fortnite menu.

## Using compat tools outside Steam (Heroic, Lutris, ...)

Steam finds compat tools through `programs.steam.extraCompatPackages`, but other launchers only scan `~/.local/share/Steam/compatibilitytools.d/` on disk. Since compat tools exist in Steam's FHSenv, they aren't exposed to other launchers. A helper is provided to make it easier to use compat tools outside of Steam:

The home-manager module links each tool into `compatibilitytools.d` (per-entry symlinks, so manually installed tools are left alone). It is enabled by default upon import, and when used with NixOS, `packages` automatically defaults to `programs.steam.extraCompatPackages`:

```nix
# import nix-gaming-edge.homeModules.steam-compat-tools

# It is enabled by default upon import. To disable it:
programs.steam-compat-tools.enable = false;

# Or specify packages explicitly (e.g. on standalone Home Manager):
programs.steam-compat-tools.packages = [
  nix-gaming-edge.packages.${pkgs.stdenv.hostPlatform.system}.proton-cachyos-x86_64-v3
  pkgs.proton-ge-bin
];
```

`nix-gaming-edge.lib.mkCompatToolsDir pkgs tools` instead builds a single `compatibilitytools.d`-style directory (linkFarm) from a list of packages, or an attrset when you want explicit entry names. Use it when the home-manager module isn't an option — e.g. on a NixOS system without home-manager, a tmpfiles rule can point the whole directory at the farm:

```nix
systemd.tmpfiles.rules =
  let
    farm = nix-gaming-edge.lib.mkCompatToolsDir pkgs [
      pkgs.proton-ge-bin
      nix-gaming-edge.packages.${pkgs.stdenv.hostPlatform.system}.proton-cachyos-x86_64-v3
    ];
  in
  [ "L+ /home/alice/.local/share/Steam/compatibilitytools.d - - - - ${farm}" ];
```

Note the trade-off versus the module: `L+` replaces the directory with a store symlink, so tools installed there manually (e.g. by ProtonUp) won't coexist with it.
