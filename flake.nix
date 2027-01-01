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

    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixwrap = {
      url = "github:rti/nixwrap";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    superwhisper = {
      url = "github:superultrainc/superwhisper-linux-releases";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      ...
    }:
    let
      inherit (nixpkgs) lib;
      system = "x86_64-linux";
      username = "ziad0dev";
      mk = import ./lib/mk.nix { inherit inputs lib; };
      hostHelpers = import ./lib/hosts.nix {
        inherit
          inputs
          lib
          mk
          username
          ;
        defaultSystem = system;
      };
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
          ++ hostHelpers.desktopModulesFor system;
        };
      }
      // hostHelpers.extraNixosHosts;

      darwinConfigurations = {
        mac = mk.darwin {
          inherit username;
          hostname = "mac";
          system = "aarch64-darwin";
          profile = "darwin";
          modules = [ ./hosts/darwin ];
        };
      }
      // hostHelpers.extraDarwinHosts;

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

      packages = lib.genAttrs hostHelpers.installerSystems (
        sys:
        let
          diskoFor = if inputs.disko.packages ? ${sys} then inputs.disko.packages.${sys}.disko else null;
        in
        {
          dots-install = import ./pkgs/dots-install {
            pkgs = nixpkgs.legacyPackages.${sys};
            diskoPkg = diskoFor;
            scriptsSrc = ./scripts;
          };
        }
        // lib.optionalAttrs (sys == system) (
          let
            nixosCfg = self.nixosConfigurations.nixos;
            p = nixosCfg.pkgs;
            clearstemDeps = map (r: r.newDependency) nixosCfg.config.system.replaceDependencies.replacements;
          in
          {
            # Curated list of heavy free custom/overlaid packages for CI binary
            # caching (Cachix). Never includes unfree apps or personal config.
            cache-targets =
              let
                isFreeAndRedistributable =
                  drv:
                  let
                    lic = drv.meta.license or [ ];
                    lics = if builtins.isList lic then lic else [ lic ];
                  in
                  builtins.all (l: (l.free or true) && (l.redistributable or true)) lics;
                targets = [
                  p.beets
                  p.binwalk
                  p.calibre
                  p.calibre-web
                  p.devenv
                  p.dots-cli
                  p.feather
                  p.fetch
                  p.jrnl
                  p.kiwix
                  p.ranger
                  p.rquickshare
                  p.soulseek-rs
                  p.speechd
                  p.uefi-firmware-parser
                  p.python3Packages.chromadb
                  p.python3Packages.comicapi
                  p.python3Packages.opentelemetry-instrumentation-fastapi
                  p.python3Packages.pyopenjtalk-plus
                  p.python3Packages.tables
                  (p.callPackage ./pkgs/nyxt { })
                  nixosCfg.config.home-manager.users.${username}.programs.nixcord.discord.phoenix.sunbird.package
                  inputs.bootvine.packages.${sys}.default
                  inputs.vm-curator.packages.${sys}.default
                  inputs.hyprland-preview-share-picker.packages.${sys}.default
                ]
                ++ clearstemDeps;
                badTargets = builtins.filter (drv: !(isFreeAndRedistributable drv)) targets;
              in
              assert lib.assertMsg (badTargets == [ ])
                "cache-targets must only contain free, redistributable packages; found: ${
                  lib.concatMapStringsSep ", " (d: d.name) badTargets
                }";
              p.linkFarm "dots-cache-targets" (
                map (drv: {
                  inherit (drv) name;
                  path = drv;
                }) targets
              );
          }
        )
      );

      apps = lib.genAttrs hostHelpers.installerSystems (sys: {
        install = {
          type = "app";
          program = "${self.packages.${sys}.dots-install}/bin/dots-install";
        };
      });

      formatter.${system} = nixpkgs.legacyPackages.${system}.nixfmt-tree;

      checks.${system}.vm = import ./tests/vm.nix {
        inherit inputs mk username;
        pkgs = nixpkgs.legacyPackages.${system};
      };
    };
}
