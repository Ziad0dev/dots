local home = os.getenv("HOME") or ""
local state_home = os.getenv("XDG_STATE_HOME")
if not state_home or state_home == "" then
  state_home = home .. "/.local/state"
end
local flag = state_home .. "/dots/indicators/hdr"
local monitors_lua = home .. "/.config/dots-local/hypr/monitors.lua"

local function flag_exists()
  local f = io.open(flag, "r")
  if f then
    f:close()
    return true
  end
  return false
end

local function has_hdr_monitor()
  local ok, profiles = pcall(dofile, monitors_lua)
  if not ok or type(profiles) ~= "table" then
    return false
  end
  for _, m in ipairs(profiles) do
    if type(m) == "table" and (m.supports_hdr == 1 or m.supports_hdr == true) then
      return true
    end
  end
  return false
end

local function apply_hdr(want_on)
  if not has_hdr_monitor() then
    io.stderr:write("dots-hdr: no HDR-capable monitor in " .. monitors_lua .. "\n")
    os.exit(1)
  end
  if want_on then
    local f = assert(io.open(flag, "w"))
    f:close()
  else
    os.remove(flag)
  end
  local ok = os.execute("command -v hyprctl >/dev/null 2>&1 && hyprctl eval 'if dots_reapply_monitors then dots_reapply_monitors() end' >/dev/null 2>&1")
  if not ok then
    io.stderr:write("dots-hdr: hyprctl eval failed (reload Hyprland if 10-monitors.lua changed)\n")
  end
end

local commands = {
  available = function()
    if has_hdr_monitor() then
      print("yes")
    else
      print("no")
      os.exit(1)
    end
  end,
  status = function()
    print(flag_exists() and "on" or "off")
  end,
  on = function()
    apply_hdr(true)
  end,
  off = function()
    apply_hdr(false)
  end,
  toggle = function()
    apply_hdr(not flag_exists())
  end,
}

local action = commands[arg[1] or "toggle"]
if action then
  action()
else
  io.stderr:write("usage: dots-hdr [on|off|toggle|status|available]\n")
  os.exit(2)
end
