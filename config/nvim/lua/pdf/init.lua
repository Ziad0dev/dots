-- pdf — an Acrobat-shaped toolbox inside Neovim.
--
--   :Pdf              menu of every tool        (<leader>pp)
--   :Pdf <tool>       run one                   (:Pdf sign, :Pdf redact, ...)
--   :Pdf raw <args>   straight to `dots-pdf`
--
-- All edits are written to a NEW file beside the original (never in place) and
-- the result opens in the viewer, so tools chain: highlight, fill, sign, ...
-- Engines live in scripts/dots-pdf*.{sh,js}; this file is only the UI.
local core = require("pdf.core")
local edit_actions = require("pdf.actions_edit")
local inspect_actions = require("pdf.actions_inspect")

local M = {}

local actions = {}
vim.list_extend(actions, inspect_actions.head)
vim.list_extend(actions, edit_actions)
vim.list_extend(actions, inspect_actions.tail)

local by_id = {}
for _, a in ipairs(actions) do
  by_id[a.id] = a
end

--- Run an action by id on the current target PDF.
function M.run(id, sel)
  local a = by_id[id]
  if not a then
    return core.notify("unknown tool: " .. tostring(id), vim.log.levels.ERROR)
  end
  -- tools that need no document
  if id:match("^sign%-") or id == "from-images" or id == "from-office" then
    return a.run(nil, sel)
  end
  core.target(function(pdf)
    a.run(pdf, sel)
  end)
end

function M.menu()
  core.select(actions, {
    prompt = "PDF tools",
    format_item = function(a)
      return a.label
    end,
  }, function(a)
    M.run(a.id)
  end)
end

-- --- wiring --------------------------------------------------------------

local KEYS = {
  p = "menu",
  v = "view",
  s = "sign",
  V = "verify",
  k = "sign-setup",
  K = "sign-image",
  i = "info",
  t = "text",
  g = "grep",
  C = "compare",
  h = "highlight",
  H = "highlight-colour",
  u = "underline",
  x = "strike",
  n = "note",
  f = "fill",
  I = "image",
  r = "redact",
  m = "merge",
  e = "extract",
  d = "delete",
  o = "reorder",
  R = "rotate",
  c = "compress",
  O = "ocr",
  l = "lock",
  L = "unlock",
  w = "watermark",
  N = "number",
  F = "form",
  M = "meta",
  b = "bookmarks",
  a = "attach",
  T = "to-images",
  G = "annotate",
  A = "arrange",
  E = "edit",
}

-- these also work on a visual selection (the selected text is the search term / anchor)
local VISUAL = { s = true, h = true, H = true, u = true, x = true, f = true, I = true, r = true }

function M.setup()
  require("pdf.buffer").setup()

  vim.api.nvim_create_user_command("Pdf", function(opts)
    local sub = opts.fargs[1]
    if not sub then
      return M.menu()
    end
    if sub == "raw" then
      local argv = vim.list_slice(opts.fargs, 2)
      return core.show("pdf", argv, "dots-pdf " .. table.concat(argv, " "))
    end
    M.run(sub)
  end, {
    nargs = "*",
    desc = "PDF tools (sign, annotate, redact, merge, ...)",
    complete = function(arg)
      local names = { "raw" }
      for _, a in ipairs(actions) do
        names[#names + 1] = a.id
      end
      return vim.tbl_filter(function(n)
        return n:find(arg, 1, true) == 1
      end, names)
    end,
  })

  for key, id in pairs(KEYS) do
    local desc = id == "menu" and "PDF tools menu" or (by_id[id] and by_id[id].label or id)
    vim.keymap.set("n", "<leader>p" .. key, function()
      if id == "menu" then
        M.menu()
      else
        M.run(id)
      end
    end, { desc = "PDF: " .. desc })
    if VISUAL[key] then
      vim.keymap.set("x", "<leader>p" .. key, function()
        M.run(id, core.selection())
      end, { desc = "PDF: " .. desc .. " (selection)" })
    end
  end
end

return M
