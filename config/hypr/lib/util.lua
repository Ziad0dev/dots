local M = {}

M.mod = "SUPER"

local function sh_quote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function M.sh(script)
    return hl.dsp.exec_cmd("sh -c " .. sh_quote(script))
end

function M.launch_or_focus(classes, cmd)
    local list = type(classes) == "table" and classes or { classes }
    return function()
        for _, c in ipairs(list) do
            local wins = hl.get_windows({ class = c })
            if wins and #wins > 0 then
                hl.dispatch(hl.dsp.focus({ window = wins[1] }))
                return
            end
        end
        hl.exec_cmd(cmd)
    end
end

-- btop over nvtop in a tmux session, in a ghostty of the given class (the
-- rules place it: dev.dots.sysmon on workspace 9, the second monitor, at
-- autostart; dev.dots.sysmon.pad on the "monitor" scratchpad, SUPER + CTRL
-- + M). Each has its own session, so the two don't resize each other.
function M.sysmon_cmd(class, session)
    assert(type(class) == "string" and class:match("^[%w._%-]+$"), "invalid sysmon class")
    assert(type(session) == "string" and session:match("^[%w._%-]+$"), "invalid sysmon session")
    local qs = sh_quote(session)
    local qtarget = sh_quote(session .. ":sysmon")
    local qclass = sh_quote("--class=" .. class)
    local script = string.format([[
tmux has-session -t %s 2>/dev/null || {
    tmux new-session -d -s %s -n sysmon "btop || exec fish"
    tmux split-window -v -t %s "nvtop || exec fish"
}
exec ghostty %s -e tmux new-session -A -s %s]], qs, qs, qtarget, qclass, qs)
    return "sh -c " .. sh_quote(script)
end

M.config_dir = os.getenv("HOME") .. "/.config/hypr"
M.state_dir = (os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")) .. "/dots/hypr"

function M.state(name)
    local ok, v = pcall(function()
        local f = io.open(M.state_dir .. "/" .. name, "r")
        if not f then return nil end
        local line = f:read("l")
        f:close()
        return line
    end)
    if not ok or v == nil or not v:match("^[%w_%-]+$") then return nil end
    return v
end

return M
