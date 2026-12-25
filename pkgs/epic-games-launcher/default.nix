{
  appimageTools,
  buildFHSEnv,
  lib,
  source, # Source from nvfetcher
  writeShellScript,
  # Like steam.override: extra packages inside the launcher's FHS env, and environment variables
  # for the launcher and the games it starts (e.g. extraPkgs = p: [ p.mangohud ]; extraEnv.MANGOHUD = true;).
  extraEnv ? { },
  extraPkgs ? pkgs: [ ],
}:

let
  pname = "epic-games-launcher";
  # nvfetcher emits the URL-encoded version; decode it for display and the seed stamp
  version = lib.replaceStrings [ "%2B" ] [ "+" ] source.version;
  inherit (source) src;

  extracted = appimageTools.extract { inherit pname version src; };
in

buildFHSEnv (
  appimageTools.defaultFhsEnvArgs
  // {
    inherit pname version;

    targetPkgs =
      pkgs:
      appimageTools.defaultFhsEnvArgs.targetPkgs pkgs
      ++ [
        # Proton is run without the Steam runtime; Wine needs gnutls for TLS (EAC bootstrapper)
        pkgs.gnutls
        pkgs.python3
        pkgs.sdl3
      ]
      ++ extraPkgs pkgs;

    runScript = writeShellScript "epic-games-launcher-run" ''
      set -euo pipefail

      DATA_DIR="''${XDG_DATA_HOME:-$HOME/.local/share}/epic-games-launcher"
      CACHE_DIR="''${XDG_CACHE_HOME:-$HOME/.cache}/epic-games-launcher"
      APPIMAGE_PATH="$DATA_DIR/EpicGamesLauncher-x86_64.AppImage"
      SEED_STAMP="$DATA_DIR/.nix-seed-version"
      mkdir -p "$DATA_DIR" "$CACHE_DIR"

      # Reseed only when the nix-provided version changes, so self-updates survive relaunches
      if [[ ! -f "$APPIMAGE_PATH" || "$(cat "$SEED_STAMP" 2>/dev/null)" != "${version}" ]]; then
        install -m755 ${src} "$APPIMAGE_PATH.tmp"
        mv -f "$APPIMAGE_PATH.tmp" "$APPIMAGE_PATH"
        echo "${version}" > "$SEED_STAMP"
      fi

      # No FUSE inside the FHS env: extract once per AppImage revision and run from cache
      # Extract from a copy without the AppImage magic, or binfmt hands it to appimage-run instead
      key="$(stat -c '%s-%Y' "$APPIMAGE_PATH")"
      APPDIR="$CACHE_DIR/$key"
      if [[ ! -x "$APPDIR/AppRun" ]]; then
        echo "Extracting Epic Games Launcher..." >&2
        find "$CACHE_DIR" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
        tmp="$(mktemp -d "$CACHE_DIR/.extract.XXXXXX")"
        cp "$APPIMAGE_PATH" "$tmp/launcher"
        printf '\0\0\0' | dd of="$tmp/launcher" bs=1 seek=8 conv=notrunc status=none
        (cd "$tmp" && ./launcher --appimage-extract >/dev/null)
        mv "$tmp/squashfs-root" "$APPDIR"
        rm -r "$tmp"
      fi

      ${lib.toShellVars extraEnv}
      ${lib.optionalString (
        extraEnv != { }
      ) "export ${lib.concatStringsSep " " (lib.attrNames extraEnv)}"}
      export APPIMAGE="$APPIMAGE_PATH" APPDIR
      export APPIMAGE_EXTRACT_AND_RUN=1
      exec "$APPDIR/AppRun" "$@"
    '';

    extraInstallCommands = ''
      install -Dm644 ${extracted}/epic-games-launcher.desktop $out/share/applications/epic-games-launcher.desktop
      substituteInPlace $out/share/applications/epic-games-launcher.desktop \
        --replace-fail 'Exec=EpicGamesLauncher' "Exec=$out/bin/epic-games-launcher"
      cp -r ${extracted}/usr/share/icons $out/share/icons
    '';

    meta = {
      description = "Official Epic Games Launcher (EGLv2 preview, native Linux AppImage)";
      homepage = "https://store.epicgames.com";
      license = lib.licenses.unfree;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      platforms = [ "x86_64-linux" ];
      mainProgram = "epic-games-launcher";
    };
  }
)
