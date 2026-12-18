local floats = {
    { name = "dots-float-lg",   class = "^(com\\.dots\\.float\\.lg)$", size = {1200, 750} },
    { name = "dots-float-md",   class = "^(com\\.dots\\.float\\.md)$", size = {1100, 700} },
    { name = "dots-float-sm",   class = "^(com\\.dots\\.float\\.sm)$", size = {900, 600} },
    { name = "dots-float-term", class = "^(com\\.dots\\.float)$",      size = {1200, 750} },
}

for _, f in ipairs(floats) do
    hl.window_rule({
        name   = f.name,
        match  = { class = f.class },
        float  = true,
        size   = f.size,
        center = true,
    })
end

hl.window_rule({
    name  = "flameshot",
    match = { class = "^(flameshot)$" },
    float = true,
    pin   = true,
})

hl.window_rule({
    name  = "satty",
    match = { class = "^(com\\.gabm\\.satty)$" },
    float = true,
})

-- Discord / Sunbird (`com.discord.libdiscord`) flickers under blur/opacity
-- effects: keep it fully opaque and exempt from blur, inactive dim and shadow
-- (incl. `dots-look glass on`), and place it on workspace 10 via window rule.
hl.window_rule({
    name      = "discord",
    match     = { class = "^(discord|com\\.discord\\.libdiscord)$" },
    workspace = "10 silent",
    opacity   = "1.0 override 1.0 override 1.0 override",
    opaque    = true,
    no_blur   = true,
    no_dim    = true,
    no_shadow = true,
})

hl.window_rule({
    name         = "zathura",
    match        = { class = "^(org\\.pwmt\\.zathura)$" },
    opacity      = "1.0 override 1.0 override 1.0 override",
    no_blur      = true,
    idle_inhibit = "fullscreen",
})

hl.window_rule({
    name             = "sysmon",
    match            = { class = "^(dev\\.dots\\.sysmon)$" },
    -- workspace 9 is the second monitor's (20-workspaces.lua)
    workspace        = "9 silent",
    no_initial_focus = true,
})

-- the scratchpad's own copy (SUPER + CTRL + M, 64-keys-scratch.lua; only
-- that key starts this class). Tauon gets its scratchpad from the launch key
-- rather than a rule, so opening it normally doesn't hide it away.
hl.window_rule({
    name      = "sysmon-pad",
    match     = { class = "^(dev\\.dots\\.sysmon\\.pad)$" },
    workspace = "special:monitor silent",
})

hl.window_rule({
    name      = "term-pad",
    match     = { class = "^(dev\\.dots\\.term\\.pad)$" },
    workspace = "special:term silent",
})

-- Main Zen launches onto workspace 1 via 80-autostart.lua so secondary /
-- Little Zen windows stay on whichever workspace you trigger them from.
hl.window_rule({
    name   = "little-zen",
    match  = { class = "^(zen-beta)$", title = "Little Zen" },
    float  = true,
    size   = {1100, 760},
    center = true,
})

hl.window_rule({
    name      = "sideterm",
    match     = { class = "^(dev\\.dots\\.sideterm)$" },
    workspace = "1 silent",
})


-- Helium/Chromium video Picture-in-Picture: small, pinned over every workspace,
-- bottom-right, aspect-locked, and it must not steal focus from what you're doing
hl.window_rule({
    name              = "helium-pip",
    match             = { class = "^(helium)$", title = "^(Picture in picture)$" },
    float             = true,
    pin               = true,
    keep_aspect_ratio = true,
    size              = {480, 270},
    move              = "100%-w-24 100%-h-24",
    no_initial_focus  = true,
})

-- dots-phone qr / wifi-qr: the code floats in the middle, sized to scan
hl.window_rule({
    name   = "dots-qr",
    match  = { class = "^(imv)$", title = "dots-qr\\.png" },
    float  = true,
    size   = "560 600",
    center = true,
})

-- dots-phone mirror: the phone's screen in its own floating window
hl.window_rule({
    name  = "dots-phone-mirror",
    match = { class = "^(scrcpy)$" },
    float = true,
})

-- Rise's settings app (Nexus.qml): a centred floating window, not a tile
hl.window_rule({
    name   = "rise-settings",
    match  = { class = "^org\\.quickshell$", title = "^Settings$" },
    float  = true,
    size   = "1000 700",
    center = true,
})
