# SPDX-FileCopyrightText: 2026 Kuva contributors
# SPDX-License-Identifier: GPL-3.0-or-later
{
  lib,
  stdenv,
  cmake,
  ninja,
  patchelf,
  qt6,
  kdePackages,
  onnxruntime,
  tesseract5,
  ffmpeg-headless,

  # Languages for "Copy text", as tesseract calls them ("fin", "deu", "jpn"…). Keep "eng":
  # nixpkgs' tesseract doesn't build without it.
  ocrLanguages ? [ "eng" ],
  # Removing the background. Exact outlines and the brushes work without it.
  withOnnxRuntime ? true,
}:

stdenv.mkDerivation {
  pname = "kuva";
  # Taken from CMakeLists.txt, so there is one place to change it.
  version =
    let
      line = lib.findFirst (lib.hasPrefix "project(kuva VERSION ") null (
        lib.splitString "\n" (builtins.readFile ./CMakeLists.txt)
      );
    in
    builtins.elemAt (lib.splitString " " line) 2;

  # Only what the build needs: a changed README doesn't mean a new build.
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./CMakeLists.txt
      ./data
      ./kuva.desktop
      ./qml
      ./shaders
      ./src
      ./third_party
    ];
  };

  strictDeps = true;

  nativeBuildInputs = [
    cmake
    ninja
    patchelf
    qt6.qtshadertools
    qt6.wrapQtAppsHook
  ];

  # The last three are plugins: the Qt hook puts them where Kuva finds them.
  buildInputs = [
    qt6.qtbase
    qt6.qtdeclarative
    qt6.qtshadertools
    qt6.qtsvg
    qt6.qtwayland
    qt6.qtimageformats
    kdePackages.kimageformats
  ];

  # After your own PATH, so your tesseract or ffmpeg is used if you have one. hyprctl and awww
  # aren't added: they have to match the ones that are running.
  qtWrapperArgs = [
    "--suffix"
    "PATH"
    ":"
    (lib.makeBinPath [
      (tesseract5.override { enableLanguages = ocrLanguages; })
      ffmpeg-headless
    ])
  ];

  # ONNX Runtime is loaded by name while running, so nothing in the binary says where it is.
  postFixup = lib.optionalString withOnnxRuntime ''
    patchelf --add-rpath ${lib.getLib onnxruntime}/lib "$out/bin/.kuva-wrapped"
  '';

  meta = {
    description = "Image viewer in Tokyo Night colours with Material 3 Expressive shapes";
    homepage = "https://github.com/Su0pp/Kuva";
    license = lib.licenses.gpl3Plus;
    platforms = lib.platforms.linux;
    mainProgram = "kuva";
  };
}
