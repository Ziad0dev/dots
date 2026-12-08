{
  lib,
  stdenvNoCC,
  fetchurl,
}:

# Type for the desktop and lock themes ported from dhrruvsharma/shell into
# rise (config/quickshell/rise/ext): the Google Fonts its installer fetches
# (Art Deco, Cathedral, Broadsheet, Wasteland, Observatory, Abyss, Devaloka,
# Siege, HUD), and Alegreya Sans, rise's body text in the grimoire look,
# pinned to one google/fonts revision. All OFL or Apache-2.0.
stdenvNoCC.mkDerivation {
  pname = "rise-theme-fonts";
  version = "0-unstable-2026-10-08";

  srcs = import ./sources.nix { inherit fetchurl; };

  dontUnpack = true;
  installPhase = ''
    runHook preInstall
    for f in $srcs; do
      install -Dm644 "$f" "$out/share/fonts/truetype/''${f#*-}"
    done
    runHook postInstall
  '';

  meta = {
    description = "Google Fonts used by rise's desktop and lock themes";
    homepage = "https://github.com/google/fonts";
    license = with lib.licenses; [
      ofl
      asl20
    ];
    platforms = lib.platforms.all;
  };
}
