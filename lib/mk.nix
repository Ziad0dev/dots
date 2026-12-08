{ inputs, lib }:

let
  overlays = import ./overlays.nix { inherit inputs; };

  mkPkgs =
    system:
    import inputs.nixpkgs {
      inherit system overlays;
      config.allowUnfree = true;
    };

  hmShared =
    {
      username,
      system,
      profile,
      homeModule,
    }:
    {
      home-manager.useGlobalPkgs = true;
      home-manager.useUserPackages = true;
      home-manager.backupFileExtension = "backup";
      home-manager.overwriteBackup = true;
      home-manager.extraSpecialArgs = {
        inherit
          inputs
          username
          system
          profile
          ;
        standalone = false;
        hmConfigName = null;
      };
      home-manager.users.${username} = {
        imports = [ (import homeModule) ];
        home.enableNixpkgsReleaseCheck = false;
      };
    };

  hmNixos = args: [
    inputs.home-manager.nixosModules.home-manager
    (hmShared args)
  ];
in
{
  inherit hmNixos;

  nixos =
    {
      hostname,
      username,
      system ? "x86_64-linux",
      profile ? "desktop",
      modules ? [ ],
      homeModule ? ../home/home.nix,
      home ? true,
    }:
    inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      specialArgs = {
        inherit
          inputs
          username
          hostname
          system
          profile
          ;
      };
      modules =
        modules
        ++ lib.optionals home (hmNixos {
          inherit
            username
            system
            profile
            homeModule
            ;
        });
    };

  home =
    {
      name,
      username,
      system ? "x86_64-linux",
      profile ? "minimal",
      modules ? [ ],
    }:
    inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = mkPkgs system;
      extraSpecialArgs = {
        inherit
          inputs
          username
          system
          profile
          ;
        standalone = true;
        hmConfigName = name;
      };
      modules = [ ../home/home.nix ] ++ modules;
    };
}
