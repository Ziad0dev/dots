{
  lib,
  system ? "x86_64-linux",
  profile ? "minimal",
  ...
}:

{
  imports = [
    ./profiles/base.nix
  ]
  ++ lib.optional (profile == "desktop") ./profiles/linux-desktop.nix
  ++ lib.optional (profile == "darwin" || lib.hasSuffix "-darwin" system) ./profiles/darwin.nix;
}
