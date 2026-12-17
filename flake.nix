{
  description = "dots — NixOS, nix-darwin, and standalone home-manager";

  inputs = {
    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";
    chaotic.inputs.home-manager.follows = "home-manager";
    nixpkgs.follows = "chaotic/nixpkgs";

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    helium = {
      url = "github:schembriaiden/helium-browser-nix-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hyprland.url = "github:hyprwm/Hyprland";

    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hyprland-preview-share-picker = {
      url = "git+https://github.com/WhySoBad/hyprland-preview-share-picker?submodules=1";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    dvr-patched = {
      url = "git+https://git.sljusard.com/sljusard/dvr-patched-flake.git";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    impermanence = {
      url = "github:nix-community/impermanence";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    nix-flatpak.url = "github:gmodena/nix-flatpak";
    vpn-confinement.url = "github:Maroka-chan/VPN-Confinement";

    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    bootvine = {
      url = "git+https://codeberg.org/wvhulle/bootvine";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixcord = {
      url = "github:4evy/nixcord";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.nixpkgs-packages.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    obsidian-extensions = {
      url = "github:karaolidis/nix-obsidian-extensions";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zig-overlay = {
      url = "github:mitchellh/zig-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # no nixpkgs follows: keeps numtide's binary cache hitting
    llm-agents.url = "github:numtide/llm-agents.nix";

    vm-curator = {
      url = "github:mroboff/vm-curator";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-software-center.url = "github:snowfallorg/nix-software-center";

    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixwrap = {
      url = "github:rti/nixwrap";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ nixpkgs, chaotic, ... }:
    let
      inherit (nixpkgs) lib;
      system = "x86_64-linux";
      username = "ziad0dev";
      mk = import ./lib/mk.nix { inherit inputs lib; };

      desktopModules = [
        inputs.vpn-confinement.nixosModules.default
        chaotic.nixosModules.nyx-cache
        chaotic.nixosModules.nyx-overlay
      ]
      ++ builtins.filter (lib.hasSuffix ".nix") (lib.filesystem.listFilesRecursive ./modules);
    in
    {
      nixosConfigurations = {
        vm = mk.nixos {
          inherit username system;
          hostname = "vm";
          profile = "minimal";
          modules = [ ./hosts/vm ];
        };

        nixos = mk.nixos {
          inherit username system;
          hostname = "nixos";
          profile = "desktop";
          modules = [
            ./hosts/nixos/hardware-configuration.nix
            ./hosts/nixos/disk.nix
            ./hosts/nixos/configuration.nix
          ]
          ++ desktopModules;
        };
      };

      darwinConfigurations.mac = mk.darwin {
        inherit username;
        hostname = "mac";
        system = "aarch64-darwin";
        profile = "darwin";
        modules = [ ./hosts/darwin ];
      };

      homeConfigurations =
        lib.mapAttrs
          (
            name: cfg:
            mk.home {
              inherit name username;
              inherit (cfg) system profile;
            }
          )
          {
            "${username}@linux" = {
              inherit system;
              profile = "minimal";
            };
            "${username}@linux-desktop" = {
              inherit system;
              profile = "desktop";
            };
            "${username}@mac" = {
              system = "aarch64-darwin";
              profile = "darwin";
            };
          };

      devShells.${system}.zig =
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        pkgs.mkShell {
          packages = [
            pkgs.zig
            pkgs.zls
          ];
        };

      formatter.${system} = nixpkgs.legacyPackages.${system}.nixfmt-tree;

      checks.${system}.vm = import ./tests/vm.nix {
        inherit inputs mk username;
        pkgs = nixpkgs.legacyPackages.${system};
      };
    };
}
