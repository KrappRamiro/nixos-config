# Jackbox Utility: installs community translations and fixes into Jackbox games.
# Upstream's download is an updater that fetches this same zip into its own folder, which can't work from the read-only store.
# This installs the app directly, so new versions come from bumping `version` and `hash` here.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  copyDesktopItems,
  makeDesktopItem,
  unzip,
  wrapGAppsHook3,
  curl,
  fontconfig,
  gst_all_1,
  gtk3,
  libepoxy,
  libgcrypt,
  libglvnd,
  libgpg-error,
  lz4,
  makeShellWrapper,
  util-linux,
  xz,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "jackbox-utility";
  version = "1.5.3";

  src = fetchurl {
    url = "https://github.com/JackboxUtility/JackboxUtility/releases/download/${finalAttrs.version}/JackboxUtility_Linux.zip";
    hash = "sha256:9c2bb9385f67be7e6d4f36bc9fe9bccd663b72c8a719aa27c5629cb8edc632ad";
  };
  sourceRoot = ".";

  nativeBuildInputs = [
    autoPatchelfHook
    copyDesktopItems
    makeShellWrapper
    unzip
    wrapGAppsHook3
  ];

  buildInputs = [
    curl
    fontconfig
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
    gst_all_1.gstreamer
    gtk3
    libepoxy
    libgcrypt
    libgpg-error
    lz4
    stdenv.cc.cc.lib
    util-linux
    xz
  ];

  # libepoxy opens libGL and libEGL by name at run time.
  runtimeDependencies = [ libglvnd ];

  # Only libdartjni.so wants it: the Java bridge, which the app doesn't load on Linux.
  autoPatchelfIgnoreMissingDeps = [ "libjvm.so" ];

  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall

    mkdir -p $out/opt/jackbox-utility $out/bin
    cp -r JackboxUtility data lib $out/opt/jackbox-utility/
    # The zip doesn't mark them as executable.
    chmod +x $out/opt/jackbox-utility/{JackboxUtility,lib/crashpad_handler}
    install -Dm644 data/flutter_assets/assets/logo.png $out/share/pixmaps/jackbox-utility.png

    runHook postInstall
  '';

  # The app calls `unzip` to unpack the patches it downloads.
  # The crash reporter writes `.sentry-native` in the current directory, so start in the app's own data folder.
  postFixup = ''
    makeShellWrapper $out/opt/jackbox-utility/JackboxUtility $out/bin/jackbox-utility \
      "''${gappsWrapperArgs[@]}" \
      --prefix PATH : ${lib.makeBinPath [ unzip ]} \
      --run 'd="''${XDG_DATA_HOME:-$HOME/.local/share}/JackboxUtility.JackboxUtility_App"; mkdir -p "$d" && cd "$d"'
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "jackbox-utility";
      desktopName = "Jackbox Utility";
      comment = "Install translations and fixes for Jackbox games";
      exec = "jackbox-utility";
      icon = "jackbox-utility";
      categories = [ "Game" ];
      startupWMClass = "JackboxUtility";
    })
  ];

  meta = {
    description = "Installs community translations and fixes for Jackbox games";
    homepage = "https://github.com/JackboxUtility/JackboxUtility";
    license = lib.licenses.gpl3Only;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "jackbox-utility";
  };
})
