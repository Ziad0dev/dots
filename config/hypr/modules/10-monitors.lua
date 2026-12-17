-- Monitor profiles (exact mode, position, rotation, HDR calibration) belong
-- to one machine, so they stay out of this public repo: this loads them from
-- ~/.config/dots-local/hypr/monitors.lua, a file returning a list of
-- hl.monitor() tables. Outputs without a profile get their preferred mode,
-- placed automatically.
local profiles = {}
local ok, loaded = pcall(dofile, os.getenv("HOME") .. "/.config/dots-local/hypr/monitors.lua")
if ok and type(loaded) == "table" then
    profiles = loaded
end

local state_home = os.getenv("XDG_STATE_HOME")
if not state_home or state_home == "" then
    state_home = os.getenv("HOME") .. "/.local/state"
end
local hdr_flag = state_home .. "/dots/indicators/hdr"

local function hdr_enabled()
    local f = io.open(hdr_flag, "r")
    if f then
        f:close()
        return true
    end
    return false
end

local function apply_profile(profile)
    local cfg = {}
    for k, v in pairs(profile) do
        cfg[k] = v
    end
    -- Outputs marked supports_hdr in the local profile default to SDR and
    -- switch to HDR when the dots-hdr indicator file is present.
    if cfg.supports_hdr == 1 or cfg.supports_hdr == true then
        local sdr_cm = (cfg.cm == nil or cfg.cm == "hdr") and "srgb" or cfg.cm
        cfg.cm = hdr_enabled() and "hdr" or sdr_cm
    end
    hl.monitor(cfg)
end

local byOutput = {}
for _, m in ipairs(profiles) do
    byOutput[m.output] = m
    apply_profile(m)
end

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

local function reapply()
    for _, m in ipairs(hl.get_monitors()) do
        local profile = byOutput[m.name]
        if profile then
            apply_profile(profile)
        else
            hl.monitor({ output = m.name, mode = "preferred", position = "auto", scale = "auto" })
        end
    end
end

-- Called by dots-hdr via `hyprctl eval` so HDR toggles without a full reload.
_G.dots_reapply_monitors = reapply

hl.on("monitor.added", function(m)
    reapply()
    hl.notification.create({ text = "Monitor connected: " .. m.name, timeout = 3000, icon = "ok" })
end)

hl.on("monitor.removed", function(m)
    hl.notification.create({ text = "Monitor disconnected: " .. m.name, timeout = 3000, icon = "hint" })
end)
