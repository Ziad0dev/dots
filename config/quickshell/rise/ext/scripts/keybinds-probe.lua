-- The keybinds manager's reader (scripts/keybinds.py runs it).
--
-- Runs the Hyprland Lua config with a stand-in `hl` that records every
-- hl.bind() instead of registering it, then prints the binds as JSON: the
-- key string as evaluated, the dispatcher (its hl.dsp path and arguments),
-- the options, the submap, and the file and line the call came from. Loops
-- and helper functions run as they would in Hyprland, so the binds they make
-- come out resolved too.
--
-- Nothing is carried out: hl.exec_cmd, event callbacks and timers do
-- nothing, os/io calls that change anything are stubbed out, and C modules
-- can't be loaded. Dispatcher names are checked against Hyprland's own API
-- stubs, so a misspelt one fails here rather than at the next reload.
--
-- usage: lua keybinds-probe.lua <config dir> [main file] [api stubs]

local dir = assert(arg[1], "usage: keybinds-probe.lua <config dir> [main file] [api stubs]")
local main = arg[2] or (dir .. "/hyprland.lua")

local stdout = io.stdout
local realOpen = io.open
local realPopen = io.popen
local realLines = io.lines
local realLoadfile = loadfile
local realDofile = dofile
local getinfo = debug.getinfo
local sethook = debug.sethook
local traceback = debug.traceback

local scriptDir = getinfo(1, "S").source:match("^@(.*)/[^/]+$")
    or (arg[0] and arg[0]:match("^(.*)/[^/]+$"))
    or "."
local origPath = package.path
package.path = scriptDir .. "/?.lua;" .. origPath
local probe = require("keybinds_probe_json")
package.path = origPath

-- rise: NixOS keeps Hyprland's stubs in the system profile, not /usr.
local function resolveStubs(explicit)
    if explicit then
        return explicit
    end
    for _, p in ipairs({ "/usr/share/hypr/stubs/hl.meta.lua", "/run/current-system/sw/share/hypr/stubs/hl.meta.lua" }) do
        local f = realOpen(p, "r")
        if f then
            f:close()
            return p
        end
    end
    return "/usr/share/hypr/stubs/hl.meta.lua"
end

local spec = probe.loadSpec(resolveStubs(arg[3]), realOpen)
local state = probe.makeHl(dir, spec, getinfo)
hl = state.hl

-- ── A sandbox for the rest ──────────────────────────────────────────────────

local prints = {}

local function capture(...)
    local parts = {}
    for i = 1, select("#", ...) do
        parts[i] = tostring((select(i, ...)))
    end
    prints[#prints + 1] = table.concat(parts, "\t")
end

local function refuse()
    return nil, "not allowed while reading binds"
end

-- Normalize a path and reject any ".." traversal or NUL bytes so config
-- probing can only read files inside `dir`.
local function normalizePath(p)
    if type(p) ~= "string" or p:find("\0", 1, true) then
        return nil
    end
    local abs = p:sub(1, 1) == "/"
    local parts = {}
    for seg in p:gmatch("[^/]+") do
        if seg == ".." then
            return nil
        elseif seg ~= "." then
            parts[#parts + 1] = seg
        end
    end
    return (abs and "/" or "") .. table.concat(parts, "/")
end

local cleanDir = assert(normalizePath(dir), "invalid config dir")
local homeDir = os.getenv("HOME")
local hyprConfigDir = homeDir and normalizePath(homeDir .. "/.config/hypr") or nil
local xdgState = os.getenv("XDG_STATE_HOME") or (homeDir and (homeDir .. "/.local/state") or nil)
local hyprStateDir = xdgState and normalizePath(xdgState .. "/dots/hypr") or nil

local function underDir(norm, root)
    return root ~= nil and (norm == root or norm:sub(1, #root + 1) == root .. "/")
end

local function safePath(p, allowState)
    if type(p) ~= "string" or p:find("\0", 1, true) then
        return nil, "not allowed while reading binds"
    end
    local norm = normalizePath(p)
    if not norm then
        return nil, "not allowed while reading binds"
    end
    if underDir(norm, cleanDir) or underDir(norm, hyprConfigDir) or (allowState and underDir(norm, hyprStateDir)) then
        return norm
    end
    if p:sub(1, 1) ~= "/" then
        local joined = normalizePath(cleanDir .. "/" .. p)
        if joined and underDir(joined, cleanDir) then
            return joined
        end
    end
    return nil, "not allowed while reading binds"
end

print = capture
io.write = capture
io.popen = refuse
io.input = refuse
io.output = refuse
io.tmpfile = refuse
io.lines = function(path, ...)
    if path == nil then
        return refuse()
    end
    local sp, err = safePath(path, true)
    if not sp then
        error(err, 2)
    end
    return realLines(sp, ...)
end
io.open = function(path, mode)
    if mode and mode:find("[wa+]") then
        return refuse()
    end
    local sp, err = safePath(path, true)
    if not sp then
        return nil, err
    end
    return realOpen(sp, mode)
end
loadfile = function(path, mode, env)
    local sp, err = safePath(path)
    if not sp then
        return nil, err
    end
    return realLoadfile(sp, mode, env)
end
dofile = function(path)
    local sp, err = safePath(path)
    if not sp then
        error(err, 2)
    end
    return realDofile(sp)
end
os.execute = refuse
os.remove = refuse
os.rename = refuse
os.tmpname = refuse
os.exit = function() error("os.exit called", 2) end
package.loadlib = refuse
package.cpath = ""
package.path = cleanDir .. "/?.lua;" .. cleanDir .. "/?/init.lua"

local function resolveFiles(safeFolder, leaf, path)
    if not leaf:find("%*") then
        return { path:find("%.lua$") and path or path .. ".lua" }
    end
    local files = {}
    local pat = "^" .. leaf:gsub("[%^%$%(%)%%%.%[%]%+%-%?]", "%%%0"):gsub("%*", ".*") .. "$"
    local ls = realPopen("ls -1 -- '" .. safeFolder:gsub("'", "'\\''") .. "' 2>/dev/null")
    if ls then
        for entry in ls:lines() do
            if entry:find(pat) then
                files[#files + 1] = safeFolder .. "/" .. entry
            end
        end
        ls:close()
    end
    table.sort(files)
    return files
end

local function loadChunk(file)
    local sf, fErr = safePath(file)
    if not sf then
        error(fErr, 2)
    end
    local chunk, err = realLoadfile(sf)
    if not chunk then
        error(err, 2)
    end
    return chunk()
end

-- rise: Hyprland's require also takes a path relative to the requiring file,
-- with a `*` glob in its last part (`require("./modules/*.lua")` loads every
-- match, in name order). Plain module names go to Lua's own require.
local realRequire = require
require = function(name)
    if type(name) ~= "string" or name:find("\0", 1, true) or name:find("%.%.") then
        error("not allowed while reading binds", 2)
    end
    if not (name:find("^%./") or name:find("%*")) then
        return realRequire(name)
    end
    local src = getinfo(2, "S").source
    local base = src:sub(1, 1) == "@" and src:sub(2):match("^(.*)/[^/]*$") or cleanDir
    local path = base .. "/" .. name:gsub("^%./", "")
    local folder, leaf = path:match("^(.*)/([^/]*)$")
    local safeFolder, folderErr = safePath(folder)
    if not safeFolder then
        error(folderErr, 2)
    end
    local last
    for _, file in ipairs(resolveFiles(safeFolder, leaf, path)) do
        last = loadChunk(file)
    end
    return last
end

-- Remove debug from the guest environment so untrusted config code can't
-- inspect upvalues or clear the instruction hook.
debug = nil

-- Hyprland has a watchdog for runaway configs; so does this.
sethook(function() error("the config ran too long", 2) end, "", 50000000)

local chunk, loadErr = realLoadfile(main)
local ok, err = false, loadErr
if chunk then
    ok, err = xpcall(chunk, traceback)
end

sethook()

stdout:write(probe.encode({
    ok = ok,
    error = ok and "" or tostring(err),
    binds = state.binds,
    unbinds = state.unbinds,
    prints = prints,
    strict = spec ~= nil,
}), "\n")
