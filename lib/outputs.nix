# Shared outputs for both flake.nix and default.nix (.tack/).
inputs@{
  self,
  nixpkgs,
  chaotic,
  ...
}:
let
  inherit (nixpkgs) lib;
  mk = import ./mk.nix { inherit inputs lib; };

  systems = [
    "x86_64-linux"
    "aarch64-linux"
    "aarch64-darwin"
  ];
  forAll = lib.genAttrs systems;

  username = "ziad0dev";

  chaoticModules = [
    chaotic.nixosModules.nyx-cache
    chaotic.nixosModules.nyx-overlay
  ];

  # every file under modules/ is a desktop NixOS module, so adding one is just
  # creating the file (git add it — untracked files are invisible to the flake)
  desktopModules = [
    inputs.vpn-confinement.nixosModules.default
  ]
  ++ builtins.filter (lib.hasSuffix ".nix") (lib.filesystem.listFilesRecursive ../modules);
in
{
  nixosConfigurations = {

    # test host: disko + impermanence + home-manager; no secret fixtures
    vm = mk.nixos {
      inherit username;
      hostname = "vm";
      system = "x86_64-linux";
      profile = "minimal";
      modules = [ ../hosts/vm ];
    };

    # installer ISO: `dots-install vm` offline (prebuilt), `dots-install
    # nixos` online (built from this flake into the new disk's store)
    installer = mk.nixos {
      inherit username;
      hostname = "dots-installer";
      system = "x86_64-linux";
      home = false;
      modules = [
        ../hosts/installer
        {
          dots.installer.hosts.vm = self.nixosConfigurations.vm;
          dots.installer.onlineHosts.nixos = self.nixosConfigurations.nixos;
        }
      ];
    };

    nixos = mk.nixos {
      inherit username;
      hostname = "nixos";
      system = "x86_64-linux";
      profile = "desktop";
      modules = [
        ../hosts/nixos/hardware-configuration.nix
        ../hosts/nixos/disk.nix
        ../hosts/nixos/configuration.nix
      ]
      ++ desktopModules
      ++ chaoticModules;
    };
  };

  darwinConfigurations.mac = mk.darwin {
    inherit username;
    hostname = "mac";
    system = "aarch64-darwin";
    profile = "desktop";
    modules = [ ../hosts/darwin ];
  };

  homeConfigurations = lib.mapAttrs (name: args: mk.home ({ inherit name username; } // args)) {

    "${username}@mac" = {
      system = "aarch64-darwin";
      profile = "desktop";
    };

    "${username}@linux" = {
      system = "x86_64-linux";
      profile = "minimal";
    };

    "${username}@linux-desktop" = {
      system = "x86_64-linux";
      profile = "desktop";
    };

    "${username}@aarch64-linux" = {
      system = "aarch64-linux";
      profile = "minimal";
    };
  };

  formatter = forAll (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);

  checks.x86_64-linux.vm = import ../tests/vm.nix {
    inherit inputs mk username;
    pkgs = nixpkgs.legacyPackages.x86_64-linux;
  };

  templates = {
    zig = {
      path = ../templates/zig;
      description = "Zig — matched zls pairs (default / edge / nightly)";
    };
    rust = {
      path = ../templates/rust;
      description = "Rust stable + rust-analyzer";
    };
    haskell = {
      path = ../templates/haskell;
      description = "GHC + HLS (+ Clash, commented)";
    };
    beam = {
      path = ../templates/beam;
      description = "Elixir OTP-matched + elixir-ls";
    };
    c = {
      path = ../templates/c;
      description = "C/C++ clangStdenv + clangd + mold + bear";
    };
    lisp = {
      path = ../templates/lisp;
      description = "SBCL + ocicl (project-local systems)";
    };
    python = {
      path = ../templates/python;
      description = "Python nix-first + uv escape hatch";
    };
    typst = {
      path = ../templates/typst;
      description = "Typst reproducible builds";
    };
    latex = {
      path = ../templates/latex;
      description = "LaTeX latexmk + reproducible nix build";
    };
  };
}
