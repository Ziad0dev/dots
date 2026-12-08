-- Window placement, floating tags, open rules, and focus-follow-mouse helpers
-- for lib/workspace_modes.lua.

local M = {}

M.FLOATED_TAG = "dots-mode-floated"
local OPENED_TAG = "dots-mode-opened"
local OPEN_RULE = "dots-floating-open-"
local LAST_WORKSPACE = 2147483647
local OPEN_WIDTH = "min(1100,monitor_w*0.64)"
local OPEN_HEIGHT = "min(760,monitor_h*0.68)"

local function set_floating(window, floating)
    hl.dispatch(hl.dsp.window.float({ action = floating and "on" or "off", window = window }))
end

local function set_claimed(window, claimed)
    hl.dispatch(hl.dsp.window.tag({ tag = (claimed and "+" or "-") .. M.FLOATED_TAG, window = window }))
end

local function claimed()
    local addresses = {}
    for _, window in ipairs(hl.get_windows({ tag = M.FLOATED_TAG })) do
        addresses[window.address] = true
    end
    return addresses
end

-- Special workspaces (the scratchpad) and named ones, which report a negative
-- id, keep whatever state a window arrived with.
function M.floating_workspace(state, id)
    id = tonumber(id)
    if not id or id < 1 then
        return false
    end
    local mode = state.modes[tostring(id)]
    if mode then
        return mode == "floating"
    end
    return state.default_mode == "floating"
end

function M.anything_floats(state)
    if state.default_mode == "floating" then
        return true
    end
    for _, mode in pairs(state.modes) do
        if mode == "floating" then
            return true
        end
    end
    return false
end

function M.has_leftovers()
    return #hl.get_windows({ tag = M.FLOATED_TAG }) > 0
end

-- A window the mode floats takes a comfortable size in the middle of its
-- monitor, each stepped from the last so a workspace floated all at once
-- doesn't stack every window exactly on the one beneath.
local function place(state, window)
    local monitor = window.monitor
    if not monitor or not monitor.width then
        return
    end
    local width = math.floor(monitor.width / monitor.scale)
    local height = math.floor(monitor.height / monitor.scale)
    if (monitor.transform or 0) % 2 == 1 then
        width, height = height, width
    end
    local reserved = monitor.reserved or {}
    width = width - (reserved.left or 0) - (reserved.right or 0)
    height = height - (reserved.top or 0) - (reserved.bottom or 0)

    hl.dispatch(hl.dsp.window.resize({
        x = math.min(1100, math.floor(width * 0.64)),
        y = math.min(760, math.floor(height * 0.68)),
        relative = false,
        window = window,
    }))
    hl.dispatch(hl.dsp.window.center({ window = window }))
    state.cascade = (state.cascade + 1) % 5
    hl.dispatch(hl.dsp.window.move({
        x = state.cascade * 24 - 48,
        y = state.cascade * 24 - 48,
        relative = true,
        window = window,
    }))
end

-- A window already floating on its own (a float rule, a dialog, one floated by
-- hand) is left unclaimed, so it still floats when the mode ends; a fullscreen
-- one is left as it is. Every tiled window is claimed before any is floated:
-- floating one member of a group floats the rest.
local function float_for_mode(state, windows)
    local claiming = {}
    for _, window in ipairs(windows) do
        if not window.floating and (window.fullscreen or 0) == 0 then
            set_claimed(window, true)
            table.insert(claiming, window)
        end
    end
    for _, window in ipairs(claiming) do
        set_floating(window, true)
        place(state, window)
    end
end

-- Tiling a pinned window would unpin it too, so the mode leaves it be.
local function tile_for_mode(window, mine)
    if not mine[window.address] or window.pinned then
        return
    end
    set_claimed(window, false)
    set_floating(window, false)
end

local function default_floating_ranges(modes)
    local ranges, tiled = {}, {}
    for id, mode in pairs(modes) do
        local n = tonumber(id)
        if n and n >= 1 and mode ~= "floating" then
            table.insert(tiled, n)
        end
    end
    table.sort(tiled)
    local from = 1
    for _, n in ipairs(tiled) do
        if n > from then
            table.insert(ranges, { from, n - 1 })
        end
        from = n + 1
    end
    table.insert(ranges, { from, LAST_WORKSPACE })
    return ranges
end

local function explicit_floating_ranges(modes)
    local ranges = {}
    for id, mode in pairs(modes) do
        local n = tonumber(id)
        if n and n >= 1 and mode == "floating" then
            table.insert(ranges, { n, n })
        end
    end
    table.sort(ranges, function(a, b) return a[1] < b[1] end)
    return ranges
end

local RANGE_BUILDERS = {
    [true] = default_floating_ranges,
    [false] = explicit_floating_ranges,
}

-- The size a window opening on a floating workspace gets, and where: centred,
-- stepped from the last. Its own size isn't settled when the rule places it,
-- so the position is worked out from the size the rule gives it.
local function open_position(cascade)
    local step = cascade * 24 - 48
    return string.format("(monitor_w-%s)/2+(%d) (monitor_h-%s)/2+(%d)", OPEN_WIDTH, step, OPEN_HEIGHT, step)
end

-- A window opening on a floating workspace floats from its first frame instead
-- of opening tiled and shrinking into place. Modal dialogs and windows already
-- floating via their own rules (`float = false`) are left alone at their own
-- size/position and unclaimed so switching modes doesn't tile them later.
function M.sync_open_rules(state)
    local ranges = RANGE_BUILDERS[state.default_mode == "floating"](state.modes)
    for i, range in ipairs(ranges) do
        hl.window_rule({
            name = OPEN_RULE .. i,
            enabled = true,
            match = { workspace = string.format("r[%d-%d]", range[1], range[2]), modal = false, float = false },
            float = true,
            size = OPEN_WIDTH .. " " .. OPEN_HEIGHT,
            move = open_position(state.cascade),
            tag = "+" .. OPENED_TAG,
        })
    end
    for i = #ranges + 1, state.open_rules do
        hl.window_rule({ name = OPEN_RULE .. i, enabled = false })
    end
    state.open_rules = math.max(state.open_rules, #ranges)
end

-- A rule's tag leaves with the rule, so a window the open rule floated is
-- claimed as it opens, and the mode tiles it again when it ends. (A rule's
-- tags are listed with a trailing "*".)
function M.claim_opened(state, window)
    for _, tag in ipairs(window.tags or {}) do
        if tag == OPENED_TAG or tag == OPENED_TAG .. "*" then
            set_claimed(window, true)
            state.cascade = (state.cascade + 1) % 5
            M.sync_open_rules(state)
            return
        end
    end
end

-- The workspace is passed in when a window is still on its way to it.
function M.arrange(state, windows, workspace)
    local floating = {}
    local mine = claimed()
    for _, window in ipairs(windows) do
        local id = tonumber(workspace and workspace.id or (window.workspace and window.workspace.id))
        if id and id >= 1 then
            if M.floating_workspace(state, id) then
                table.insert(floating, window)
            else
                tile_for_mode(window, mine)
            end
        end
    end
    float_for_mode(state, floating)
end

-- Overlapping windows are placed with the pointer, so a floating workspace
-- focuses on click rather than hover; every other workspace keeps your own
-- follow_mouse.
function M.update_input(state)
    local workspace = hl.get_active_workspace()
    local active = workspace ~= nil and M.floating_workspace(state, workspace.id)
    if active == state.input.floating then
        return
    end
    state.input.floating = active
    hl.config({ input = { follow_mouse = active and 0 or state.input.follow_mouse } })
end

return M
