-- Per-workspace layouts (Omarchy 4.5's workspace modes): each workspace tiles
-- (dwindle), scrolls, or floats; `dots-layout` cycles and sets them (SUPER + T)
-- and the bar shows and picks them. Ported from basecamp/omarchy
-- default/hypr/workspace-modes.lua (MIT), without its titlebars and dock.
--
-- Hyprland has dwindle and scrolling as tiled layouts but nothing that floats
-- a whole workspace, so floating is applied to the windows themselves. Ending
-- the mode tiles again only the windows the mode floated, so each one is
-- tagged: the tag lives on the window, follows it between workspaces and
-- survives a config reload, none of which a table here would do.
--
-- The choices live in ~/.local/state/dots/workspace-layouts as `default=<mode>`
-- and `<workspace>=<mode>` lines, read as data (never run as code).

local rules = require("lib.workspace_rules")

local M = {}

local MODES = { dwindle = true, scrolling = true, floating = true }

local state = {
    modes = {},
    -- workspaces handed back to the default, whose layout rule follows it
    following = {},
    default_mode = nil,
    watching = false,
    cascade = 0,
    open_rules = 0,
    input = {},
}

local function state_file()
    local base = os.getenv("XDG_STATE_HOME")
    if not base or base == "" then
        base = (os.getenv("HOME") or "") .. "/.local/state"
    end
    return base .. "/dots/workspace-layouts"
end

-- Windows arrive by opening and by being carried in, and a window rule only
-- fires for the first. One carried back out gives up the floating the mode
-- gave it.
local function watch()
    if state.watching then
        return
    end
    state.watching = true
    state.input.follow_mouse = hl.get_config("input.follow_mouse")

    hl.on("window.open", function(window)
        rules.claim_opened(state, window)
        rules.arrange(state, { window })
    end)
    -- the move is still being committed when this fires: let it land first
    hl.on("window.move_to_workspace", function(window, workspace)
        hl.timer(function() rules.arrange(state, { window }, workspace) end, { type = "oneshot", timeout = 1 })
    end)
    hl.on("window.fullscreen", function(window)
        hl.timer(function() rules.arrange(state, { window }) end, { type = "oneshot", timeout = 1 })
    end)
    hl.on("workspace.active", function() rules.update_input(state) end)
    hl.on("monitor.focused", function() rules.update_input(state) end)
end

local function apply_default_layout(mode)
    if mode ~= "floating" then
        hl.config({ general = { layout = mode } })
    end
end

local function tiled_fallback(mode)
    return (mode ~= "floating" and mode) or hl.get_config("general.layout")
end

local SET_TARGET = {
    default = function(_, mode)
        state.default_mode = mode
        apply_default_layout(mode)
        -- a workspace handed back to the default got a rule naming the old
        -- one (workspace rules can't be removed): point those at the new one
        local tiled = tiled_fallback(mode)
        for ws in pairs(state.following) do
            hl.workspace_rule({ workspace = ws, layout = tiled })
        end
        rules.sync_open_rules(state)
        rules.arrange(state, hl.get_windows())
        rules.update_input(state)
    end,
    workspace = function(workspace, mode)
        local ws = tostring(workspace)
        -- floating keeps the tiled layout the workspace had, for the way back out
        if mode ~= "floating" then
            hl.workspace_rule({ workspace = ws, layout = mode })
        end
        state.modes[ws] = mode
        state.following[ws] = nil
        rules.arrange(state, hl.get_workspace_windows(ws))
        rules.sync_open_rules(state)
        rules.update_input(state)
    end,
}

-- One workspace's mode, or the default (workspace = nil).
function M.set(workspace, mode)
    if not MODES[mode] then
        return
    end
    watch()
    SET_TARGET[workspace == nil and "default" or "workspace"](workspace, mode)
end

-- A workspace given back to the default.
function M.clear(workspace)
    workspace = tostring(workspace)
    state.modes[workspace] = nil
    state.following[workspace] = true
    hl.workspace_rule({ workspace = workspace, layout = tiled_fallback(state.default_mode) })
    watch()
    rules.arrange(state, hl.get_workspace_windows(workspace))
    rules.sync_open_rules(state)
    rules.update_input(state)
end

local function parse_line(line)
    local key, mode = line:match("^%s*([%w]+)%s*=%s*(%a+)%s*$")
    if not key or not MODES[mode] then
        return
    end
    if key == "default" then
        state.default_mode = mode
    elseif tonumber(key) and tonumber(key) >= 1 then
        state.modes[key] = mode
    end
end

local function read_state()
    local file = io.open(state_file(), "r")
    if not file then
        return
    end
    for line in file:lines() do
        parse_line(line)
    end
    file:close()
end

-- At config load: read the saved choices and bring the open windows in line.
-- A reload is a fresh start here but not for the windows, so a default that no
-- longer floats still has to give back what it floated.
function M.load()
    read_state()
    if state.default_mode then
        apply_default_layout(state.default_mode)
    end
    for workspace, mode in pairs(state.modes) do
        if mode ~= "floating" then
            hl.workspace_rule({ workspace = workspace, layout = mode })
        end
    end
    if rules.anything_floats(state) or rules.has_leftovers() then
        watch()
        rules.sync_open_rules(state)
        rules.arrange(state, hl.get_windows())
        rules.update_input(state)
    end
end

return M
