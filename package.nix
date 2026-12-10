{
  lib,
  appimageTools,
  buildFHSEnv,
  fetchurl,
}:
let
  source = lib.importJSON ./sources.json;
  inherit (source) version;

  src = fetchurl { inherit (source) url hash; };

  contents = appimageTools.extract {
    pname = "orca-ide";
    inherit version src;
  };

  # Orca keeps daemons and terminals alive after the launching process exits.
  dieWithParent = false;

  # `wrapAppImage` runs an already-extracted AppImage directory through `-w`.
  desktop = appimageTools.wrapAppImage {
    pname = "orca-ide-desktop";
    inherit version dieWithParent contents;
  };
in
buildFHSEnv (
  appimageTools.defaultFhsEnvArgs
  // {
    pname = "orca-ide";
    inherit version dieWithParent;

    # Upstream's CLI shim. The .deb links the same file to /usr/bin/orca-ide.
    runScript = "${contents}/resources/bin/orca-ide";

    extraInstallCommands = ''
      ln -s ${desktop}/bin/orca-ide-desktop $out/bin/orca-ide-desktop

      install -Dm444 ${contents}/orca-ide.desktop $out/share/applications/orca-ide.desktop
      sed -i 's|^Exec=AppRun|Exec=orca-ide-desktop|' $out/share/applications/orca-ide.desktop
      grep -q '^Exec=orca-ide-desktop' $out/share/applications/orca-ide.desktop

      cp -r ${contents}/usr/share/icons $out/share/icons
    '';

    passthru = { inherit contents desktop; };

    meta = {
      description = "Orca, a desktop app that runs coding agents in parallel (stablyai/orca)";
      homepage = "https://github.com/stablyai/orca";
      license = lib.licenses.mit;
      mainProgram = "orca-ide";
      platforms = [ "x86_64-linux" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  }
)
