{ pkgs, config, ... }:
{
  home.packages = [ (import ./slsk-import.nix { inherit pkgs config; }) ];
}
