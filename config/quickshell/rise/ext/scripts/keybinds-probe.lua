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
-- rise: NixOS keeps Hyprland's stubs in the system profile, not /usr.
local stubsPath = arg[3]
if not stubsPath then
    for _, p in ipairs({ "/usr/share/hypr/stubs/hl.meta.lua", "/run/current-system/sw/share/hypr/stubs/hl.meta.lua" }) do
        local f = io.open(p, "r")
        if f then
            f:close()
            stubsPath = p
            break
        end
    end
    stubsPath = stubsPath or "/usr/share/hypr/stubs/hl.meta.lua"
end

local stdout = io.stdout
local realOpen = io.open
local realPopen = io.popen
local realLines = io.lines
local realLoadfile = loadfile
local realDofile = dofile
local getinfo = debug.getinfo
local sethook = debug.sethook
local traceback = debug.traceback

-- ── JSON ────────────────────────────────────────────────────────────────────

local escapes = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

local encode

local function isArray(t)
    local n = 0
    for _ in pairs(t) do
        n = n + 1
    end
    return n > 0 and n == #t
end

encode = function(v, depth)
    depth = depth or 0
    local t = type(v)
    if t == "nil" then
        return "null"
    elseif t == "boolean" then
        return tostring(v)
    elseif t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then
            return "null"
        end
        return math.type(v) == "integer" and string.format("%d", v) or string.format("%.14g", v)
    elseif t == "string" then
        return '"' .. (v:gsub('[%c"\\]', function(c)
            return escapes[c] or string.format("\\u%04x", c:byte())
        end)) .. '"'
    elseif t == "table" then
        if depth > 8 then
            return '"<nested too deep>"'
        end
        local mt = getmetatable(v)
        if mt and mt.__qsDescribe then
            return encode(mt.__qsDescribe(v), depth + 1)
        end
        local parts = {}
        if isArray(v) then
            for i = 1, #v do
                parts[i] = encode(v[i], depth + 1)
            end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        local keys = {}
        for k in pairs(v) do
            keys[#keys + 1] = k
        end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for _, k in ipairs(keys) do
            parts[#parts + 1] = encode(tostring(k)) .. ":" .. encode(v[k], depth + 1)
        end
        return "{" .. table.concat(parts, ",") .. "}"
    elseif t == "function" then
        return '{"__function":true}'
    end
    return encode(tostring(v))
end

-- ── Dispatcher names, from Hyprland's API stubs ─────────────────────────────

-- { [""] = { exec_cmd = "fn", window = "window", … }, window = { close = "fn", … } }
local function loadSpec(path)
    local f = realOpen(path, "r")
    if not f then
        return nil
    end
    local spec, cur = {}, nil
    for line in f:lines() do
        local cls = line:match("^%-%-%-@class HL%.Dsp(%a*)Namespace")
        if cls then
            cur = cls:lower()
            spec[cur] = spec[cur] or {}
        elseif cur and not line:match("^%-%-%-") then
            cur = nil
        elseif cur then
            local name, kind = line:match("^%-%-%-@field ([%w_]+) (%S+)")
            if name then
                local ns = kind:match("^HL%.Dsp(%a+)Namespace$")
                spec[cur][name] = ns and ns:lower() or "fn"
            end
        end
    end
    f:close()
    return spec[""] and spec or nil
end

local spec = loadSpec(stubsPath)

local Dispatcher = {}
Dispatcher.__tostring = function() return "HL.Dispatcher" end
Dispatcher.__qsDescribe = function(d)
    local args = {}
    for i = 1, d.n do
        args[i] = d.args[i] == nil and "<nil>" or d.args[i]
    end
    return { path = d.path, args = args }
end

-- hl.dsp and its namespaces. `kind` is "fn", a namespace's spec table, or
-- nil when there are no stubs (then any name goes).
local function dspNode(path, kind)
    return setmetatable({}, {
        __index = function(_, k)
            if type(k) ~= "string" then
                return nil
            end
            local full = path == "" and k or path .. "." .. k
            if spec then
                if type(kind) ~= "table" or kind[k] == nil then
                    error("hl.dsp." .. full .. " is not a dispatcher", 2)
                end
                local sub = kind[k]
                return dspNode(full, sub == "fn" and "fn" or spec[sub])
            end
            return dspNode(full, nil)
        end,
        __call = function(_, ...)
            if spec and kind ~= "fn" then
                error("hl.dsp." .. path .. " is a namespace, not a dispatcher", 2)
            end
            return setmetatable({ path = path, n = select("#", ...), args = { ... } }, Dispatcher)
        end,
    })
end

-- ── The stand-in hl ─────────────────────────────────────────────────────────

-- Callable, indexable, concatenable nothing, for every hl call whose result
-- the config might keep or chain (hl.get_active_monitor():…, rules, timers).
-- A numeric index is nil, so a query's list (hl.get_windows()) reads as
-- empty: ipairs over a Nothing that answered [1], [2], … never ended.
local Nothing
Nothing = setmetatable({}, {
    __call = function() return Nothing end,
    __index = function(_, k)
        if type(k) == "number" then
            return nil
        end
        return Nothing
    end,
    __concat = function(a, b) return (a == Nothing and "" or tostring(a)) .. (b == Nothing and "" or tostring(b)) end,
    __tostring = function() return "" end,
    __len = function() return 0 end,
})

local Keybind = {
    __index = {
        remove = function() end,
        unbind = function() end,
        set_enabled = function() end,
        is_enabled = function() return true end,
    },
}

local binds, unbinds, prints = {}, {}, {}
local submap = ""

-- The config frame an hl call came from: the nearest file under `dir`.
local function caller()
    for level = 3, 40 do
        local info = getinfo(level, "Sl")
        if not info then
            break
        end
        local src = info.source
        if src:sub(1, 1) == "@" and src:sub(2, #dir + 1) == dir then
            return src:sub(#dir + 3), info.currentline
        end
    end
    return "?", 0
end

local function describe(dsp)
    local mt = getmetatable(dsp)
    if mt == Dispatcher then
        return Dispatcher.__qsDescribe(dsp)
    elseif type(dsp) == "function" then
        return { path = "<function>", args = {} }
    elseif dsp == nil then
        return { path = "<nil>", args = {} }
    end
    return { path = "<" .. type(dsp) .. ">", args = {} }
end

hl = setmetatable({}, { __index = function() return Nothing end })
hl.dsp = dspNode("", spec and spec[""])

function hl.bind(keys, dsp, opts)
    local file, line = caller()
    binds[#binds + 1] = {
        keys = type(keys) == "string" and keys or tostring(keys),
        dsp = describe(dsp),
        opts = type(opts) == "table" and opts or nil,
        submap = submap,
        file = file,
        line = line,
    }
    return setmetatable({}, Keybind)
end

function hl.unbind(keys)
    local file, line = caller()
    unbinds[#unbinds + 1] = { keys = tostring(keys), file = file, line = line }
end

function hl.define_submap(name, a, b)
    local fn = type(a) == "function" and a or b
    local outer = submap
    submap = tostring(name)
    if type(fn) == "function" then
        fn()
    end
    submap = outer
end

function hl.get_current_submap()
    return submap
end

function hl.version()
    return "0.0.0"
end

-- ── A sandbox for the rest ──────────────────────────────────────────────────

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
    local files = {}
    if leaf:find("%*") then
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
    else
        files[1] = path:find("%.lua$") and path or path .. ".lua"
    end
    local last
    for _, file in ipairs(files) do
        local sf, fErr = safePath(file)
        if not sf then
            error(fErr, 2)
        end
        local chunk, err = realLoadfile(sf)
        if not chunk then
            error(err, 2)
        end
        last = chunk()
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

stdout:write(encode({
    ok = ok,
    error = ok and "" or tostring(err),
    binds = binds,
    unbinds = unbinds,
    prints = prints,
    strict = spec ~= nil,
}), "\n")
