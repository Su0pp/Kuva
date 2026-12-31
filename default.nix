# nix-build: builds Kuva with the nixpkgs of your system.
{
  pkgs ? import <nixpkgs> { },
}:
pkgs.callPackage ./package.nix { }
