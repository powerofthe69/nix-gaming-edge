# Epic's Easy Anti-Cheat Linux v2 service: one prebuilt binary that is both the installer
# and the socket-activated daemon. Only the ELF interpreter/rpath is patched.
{
  lib,
  autoPatchelfHook,
  source, # nvfetcher: easyanticheat-eos
  stdenv,
  systemdMinimal,
}:

stdenv.mkDerivation {
  pname = "easyanticheat-eos";
  # Epic serves one unversioned URL; nvfetcher versions it by its Last-Modified stamp.
  inherit (source) version src;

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
