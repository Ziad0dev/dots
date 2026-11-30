-- Material 3 Expressive-inspired curves: springy spatial overshoots for
-- window entrances/moves and crisp non-overshooting fades, matching Rise's
-- Motion.js curves. Select with `SUPER + ALT + A` (`dots-look anim expressive`).
hl.curve("m3Spatial",     { type = "bezier", points = { {0.38, 1.21}, {0.22, 1.00} } })
hl.curve("m3SpatialFast", { type = "bezier", points = { {0.42, 1.32}, {0.21, 0.99} } })
hl.curve("m3Decel",       { type = "bezier", points = { {0.05, 0.70}, {0.10, 1.00} } })
hl.curve("m3Accel",       { type = "bezier", points = { {0.30, 0.00}, {0.80, 0.15} } })
hl.curve("linear",        { type = "bezier", points = { {0.00, 0.00}, {1.00, 1.00} } })

hl.animation({ leaf = "windowsIn",   enabled = true, speed = 3.2, bezier = "m3Spatial",     style = "popin 84%" })
hl.animation({ leaf = "windowsOut",  enabled = true, speed = 2.2, bezier = "m3Accel",       style = "popin 88%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3.4, bezier = "m3SpatialFast", style = "slide" })

hl.animation({ leaf = "fadeIn",     enabled = true, speed = 2.4, bezier = "m3Decel" })
hl.animation({ leaf = "fadeOut",    enabled = true, speed = 1.8, bezier = "m3Accel" })
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 1.6, bezier = "m3Decel" })
hl.animation({ leaf = "fadeShadow", enabled = true, speed = 2.0, bezier = "m3Decel" })
hl.animation({ leaf = "fadeDim",    enabled = true, speed = 2.0, bezier = "m3Decel" })

hl.animation({ leaf = "border",      enabled = true, speed = 3.0, bezier = "m3Decel" })
hl.animation({ leaf = "borderangle", enabled = true, speed = 45,  bezier = "linear", style = "loop" })

hl.animation({ leaf = "workspaces",       enabled = true, speed = 3.0, bezier = "m3Spatial", style = "slidevert" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 3.0, bezier = "m3Spatial", style = "slidevert" })
