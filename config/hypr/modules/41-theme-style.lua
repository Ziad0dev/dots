-- The colour theme's window styling (config/themes/<name>/style.conf, rendered
-- by themectl): gaps, borders, rounding, shadow, blur. After 40-appearance so
-- it wins over the defaults, before 46-look so glass and game mode win over it.
pcall(dofile, (os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")) .. "/dots/theme/hypr-style.lua")
