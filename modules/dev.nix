{
  config,
  pkgs,
  ...
}:

{
  programs.nh = {
    enable = true;
    flake = config.dots.repoPath;
    clean = {
      enable = true;
      extraArgs = "--keep 3 --keep-since 4d";
    };
  };

  programs.tack.enable = true;

  nix.settings.warn-dirty = false;
  # newest release series instead of nixpkgs' default; nixVersions.stable to go back
  nix.package = pkgs.nixVersions.latest;

}
