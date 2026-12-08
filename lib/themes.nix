# Theme directory names under config/themes (excluding _-prefixed helpers).
lib:
lib.attrNames (
  lib.filterAttrs (n: t: t == "directory" && !lib.hasPrefix "_" n) (builtins.readDir ../config/themes)
)
