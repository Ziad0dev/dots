# Non-flake entrypoint backed by `.tack/` pins.
# Mirrors every output in `flake.nix` via `lib/outputs.nix`.
let
  tackInputs = import ./.tack;
  inherit (tackInputs.nixpkgs) lib;
in
lib.fix (
  self:
  (import ./lib/outputs.nix (
    tackInputs
    // {
      self = self // {
        outPath = ./.;
      };
    }
  ))
  // {
    inputs = tackInputs;
  }
)
