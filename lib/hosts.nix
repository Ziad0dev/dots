{
  inputs,
  lib,
  mk,
  username,
  defaultSystem,
}:

let
  desktopModulesFor =
    hostSys:
    [
      inputs.vpn-confinement.nixosModules.default
    ]
    ++ lib.optionals (hostSys == "x86_64-linux") [
      inputs.chaotic.nixosModules.nyx-cache
      inputs.chaotic.nixosModules.nyx-overlay
    ]
    ++ builtins.filter (lib.hasSuffix ".nix") (lib.filesystem.listFilesRecursive ../modules);

  hostEntries = builtins.readDir ../hosts;
  staticHosts = [
    "nixos"
    "vm"
    "darwin"
    "common"
  ];

  readHostValue =
    name: file: fallback:
    let
      path = ../hosts + "/${name}/${file}";
    in
    if builtins.pathExists path then import path else fallback;

  discover =
    marker:
    let
      isExtra =
        name: kind:
        kind == "directory"
        && !(builtins.elem name staticHosts)
        && builtins.pathExists (../hosts + "/${name}/${marker}");
    in
    lib.attrNames (lib.filterAttrs isExtra hostEntries);

  extraNixosHosts = lib.genAttrs (discover "configuration.nix") (
    name:
    let
      hostSys = readHostValue name "system.nix" defaultSystem;
      hostUser = readHostValue name "username.nix" username;
    in
    mk.nixos {
      username = hostUser;
      system = hostSys;
      hostname = name;
      profile = "desktop";
      modules = [
        (../hosts + "/${name}/hardware-configuration.nix")
        (../hosts + "/${name}/disk.nix")
        (../hosts + "/${name}/configuration.nix")
      ]
      ++ desktopModulesFor hostSys;
    }
  );

  extraDarwinHosts = lib.genAttrs (discover "darwin.nix") (
    name:
    mk.darwin {
      username = readHostValue name "username.nix" username;
      hostname = name;
      system = readHostValue name "system.nix" "aarch64-darwin";
      profile = "darwin";
      modules = [ (../hosts + "/${name}/darwin.nix") ];
    }
  );

  installerSystems = [
    "x86_64-linux"
    "aarch64-linux"
    "aarch64-darwin"
  ];
in
{
  inherit
    desktopModulesFor
    extraNixosHosts
    extraDarwinHosts
    installerSystems
    ;
}
