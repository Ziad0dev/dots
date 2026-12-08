{
  lib,
  profile ? "minimal",
  ...
}:

{
  imports = [
    ./profiles/base.nix
  ]
  ++ lib.optional (profile == "desktop") ./profiles/linux-desktop.nix;
}
