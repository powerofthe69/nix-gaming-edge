# Hand-pinned CachyOS binary packages (repo `cachyos`, x86_64 generic).
# The mirror drops old versions; archive.cachyos.org keeps them, hence two URLs.
# TODO: move to nvfetcher so the daily update job bumps these.
let
  mk =
    { file, sha256 }:
    {
      inherit sha256;
      urls = [
        "https://mirror.cachyos.org/repo/x86_64/cachyos/${file}"
        "https://archive.cachyos.org/archive/cachyos/${file}"
      ];
    };
in
{
  kernel = {
    version = "7.3.7";
    modDirVersion = "7.3.7-3-cachyos-eac";
    src = mk {
      file = "linux-cachyos-eac-7.3.7-3-x86_64.pkg.tar.zst";
      sha256 = "1f016955f3064d6d2e8bc29260feb6a6cee15c05cea8656a935b7590d34d4cc3";
    };
    # Only the kernel .config is taken from here (NixOS derives sysctl defaults from it).
    headers = mk {
      file = "linux-cachyos-eac-headers-7.3.7-3-x86_64.pkg.tar.zst";
      sha256 = "b62e3b3bd60d5dc276368f59e8507a18a9c74589b721df877fc88f1fe9dbc85f";
    };
  };

  systemd-boot = {
    version = "262.2_1-1";
    src = mk {
      file = "systemd-boot-cachyos-signed-262.2_1-1-x86_64.pkg.tar.zst";
      sha256 = "5553a8bf9a99c9d92414414e9914fb035608aebf009c379af0d367257aadfca6";
    };
  };

  signing-key = {
    version = "1-2";
    src = mk {
      file = "cachyos-eac-signing-key-1-2-any.pkg.tar.zst";
      sha256 = "aa7af8efed0ac20818a0fc423221507242376abab3249bac41524ddf3b4bc48d";
    };
  };
}
