-- JSON encoder, Hyprland API stub loader, and stand-in `hl` for keybinds-probe.lua.
local M = {}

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

local function encodeNumber(v)
    if v ~= v or v == math.huge or v == -math.huge then
        return "null"
    end
    return math.type(v) == "integer" and string.format("%d", v) or string.format("%.14g", v)
end

local function encodeString(v)
    return '"' .. (v:gsub('[%c"\\]', function(c)
        return escapes[c] or string.format("\\u%04x", c:byte())
    end)) .. '"'
end

local function encodeTable(v, depth)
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
end

local encoders = {
    ["nil"] = function() return "null" end,
    boolean = function(v) return tostring(v) end,
    number = encodeNumber,
    string = encodeString,
    table = encodeTable,
    ["function"] = function() return '{"__function":true}' end,
}

encode = function(v, depth)
    local fn = encoders[type(v)]
    if fn then
        return fn(v, depth or 0)
    end
    return encode(tostring(v))
end

M.encode = encode

-- ── Dispatcher names, from Hyprland's API stubs ─────────────────────────────

-- { [""] = { exec_cmd = "fn", window = "window", … }, window = { close = "fn", … } }
function M.loadSpec(path, openFn)
    local f = openFn(path, "r")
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
local function dspNode(path, kind, spec)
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
                return dspNode(full, sub == "fn" and "fn" or spec[sub], spec)
            end
            return dspNode(full, nil, spec)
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

function M.makeHl(dir, spec, getinfo)
    local binds, unbinds = {}, {}
    local submap = ""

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

    local hlStub = setmetatable({}, { __index = function() return Nothing end })
    hlStub.dsp = dspNode("", spec and spec[""], spec)

    function hlStub.bind(keys, dsp, opts)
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

    function hlStub.unbind(keys)
        local file, line = caller()
        unbinds[#unbinds + 1] = { keys = tostring(keys), file = file, line = line }
    end

    function hlStub.define_submap(name, a, b)
        local fn = type(a) == "function" and a or b
        local outer = submap
        submap = tostring(name)
        if type(fn) == "function" then
            fn()
        end
        submap = outer
    end

    function hlStub.get_current_submap() return submap end
    function hlStub.version() return "0.0.0" end

    return { hl = hlStub, binds = binds, unbinds = unbinds }
end

return M
