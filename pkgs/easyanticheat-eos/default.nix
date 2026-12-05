# Epic's Easy Anti-Cheat Linux v2 service: one prebuilt binary that is both the installer
# and the socket-activated daemon. Only the ELF interpreter/rpath is patched.
{
  lib,
  autoPatchelfHook,
  fetchurl,
  stdenv,
  systemdMinimal,
}:

stdenv.mkDerivation {
  pname = "easyanticheat-eos";
  # From the binary's .note.eac.version; Epic serves an unversioned URL, so a new
  # release shows up as a hash mismatch here.
  version = "0.1.7";

  src = fetchurl {
    url = "https://modules-cdn.eac-prod.on.epicgames.com/service/linux_x64/easyanticheat_eos_setup";
    sha256 = "f7ca164b189b88197ed8a7041bae54310f51d859ed26853c83703e1be8d4580c";
  };

  dontUnpack = true;

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [
    stdenv.cc.cc.lib
    systemdMinimal
  ];

  installPhase = ''
    runHook preInstall
    install -Dm0755 $src $out/bin/easyanticheat_eos
    runHook postInstall
  '';

  dontStrip = true;

  meta = {
    description = "Easy Anti-Cheat (Epic Online Services) Linux v2 service (prebuilt)";
    homepage = "https://www.easy.ac/support/articles#linux-setup";
    license = lib.licenses.unfree;
    mainProgram = "easyanticheat_eos";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
