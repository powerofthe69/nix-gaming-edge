# programs.epic-games-launcher: install Epic's launcher with extra environment variables and
# packages for the games it starts, in the spirit of programs.steam / steam.override.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.epic-games-launcher;

  # This flake's self-updating AppImage build. Not pkgs.epic-games-launcher: without the overlay
  # that name is nixpkgs' own, older .deb package.
  defaultPackage = pkgs.callPackage ../pkgs/epic-games-launcher {
    source = (pkgs.callPackage ../_sources/generated.nix { }).epic-games-launcher;
  };
in
{
  options.programs.epic-games-launcher = {
    enable = lib.mkEnableOption "the Epic Games Launcher";

    package = lib.mkOption {
      type = lib.types.package;
      default = defaultPackage;
      defaultText = lib.literalMD "this flake's `epic-games-launcher` package";
      description = "Launcher package to wrap. It must accept `extraEnv` and `extraPkgs` overrides.";
    };

    extraEnv = lib.mkOption {
      type =
        with lib.types;
        attrsOf (oneOf [
          bool
          int
          str
          path
        ]);
      default = { };
      example = lib.literalExpression ''
        {
          MANGOHUD = true;
          PROTON_ENABLE_WAYLAND = true;
        }
      '';
      description = ''
        Environment variables for the launcher and every game it starts. The launcher has no
        per-game environment setting, and it runs Proton directly, so this is where Proton,
        DXVK and Wine variables go.
      '';
    };

    extraPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      example = lib.literalExpression "[ pkgs.mangohud ]";
      description = "Packages added to the launcher's FHS environment (Vulkan layers, tools the games need).";
    };

    finalPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      description = "The launcher with `extraEnv` and `extraPackages` applied.";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.epic-games-launcher.finalPackage = cfg.package.override (prev: {
      extraEnv = (prev.extraEnv or { }) // cfg.extraEnv;
      extraPkgs = p: (prev.extraPkgs or (_: [ ])) p ++ cfg.extraPackages;
    });

    environment.systemPackages = [ cfg.finalPackage ];
  };
}
