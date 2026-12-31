# nix-shell: everything needed to work on Kuva. Build it there with cmake as usual.
{
  pkgs ? import <nixpkgs> { },
}:
let
  inherit (pkgs) lib qt6;
  kuva = pkgs.callPackage ./package.nix { };
in
pkgs.mkShell {
  inputsFrom = [ kuva ];
  packages = [
    (pkgs.tesseract5.override { enableLanguages = [ "eng" ]; })
    pkgs.ffmpeg-headless
  ];

  # An installed Kuva has these in its wrapper; ./build/kuva gets them from the shell.
  QT_PLUGIN_PATH = lib.makeSearchPath qt6.qtbase.qtPluginPrefix kuva.buildInputs;
  NIXPKGS_QT6_QML_IMPORT_PATH = lib.makeSearchPath qt6.qtbase.qtQmlPrefix kuva.buildInputs;
  LD_LIBRARY_PATH = lib.makeLibraryPath [ pkgs.onnxruntime ];
}
