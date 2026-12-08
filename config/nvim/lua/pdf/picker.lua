-- pdf.picker — prompts and PDF target discovery for pdf.core.
local M = {}

function M.exists(path)
  return path ~= nil and path ~= "" and vim.uv.fs_stat(path) ~= nil
end

function M.trim(s)
  local r = (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
  return r
end

function M.input(prompt, default, completion, cb)
  vim.ui.input({ prompt = prompt, default = default or "", completion = completion }, function(v)
    if v ~= nil then
      cb(v)
    end
  end)
end

function M.select(items, opts, cb)
  vim.ui.select(items, opts, function(item, idx)
    if item ~= nil then
      cb(item, idx)
    end
  end)
end

--- Ask a list of questions in order. field = { key, prompt, default, completion,
--- choices = { ... } }. A field whose `when(values)` is false is skipped.
function M.ask(fields, cb)
  local values = {}
  local function step(i)
    local f = fields[i]
    if not f then
      return cb(values)
    end
    if f.when and not f.when(values) then
      return step(i + 1)
    end
    local default = type(f.default) == "function" and f.default(values) or f.default
    if f.choices then
      M.select(f.choices, { prompt = f.prompt }, function(v)
        values[f.key] = v
        step(i + 1)
      end)
    else
      M.input(f.prompt, default, f.completion, function(v)
        values[f.key] = M.trim(v)
        step(i + 1)
      end)
    end
  end
  step(1)
end

-- --- which PDF? ----------------------------------------------------------

local function oil_pdf(is_pdf)
  local ok, oil = pcall(require, "oil")
  if not ok or vim.bo.filetype ~= "oil" then
    return nil
  end
  local entry = oil.get_cursor_entry()
  local dir = oil.get_current_dir()
  if entry and dir and is_pdf(entry.name) then
    return dir .. entry.name
  end
end

local function vimtex_pdf()
  if not vim.b.vimtex then
    return nil
  end
  local ok, out = pcall(vim.fn.eval, "b:vimtex.out()")
  if ok and M.exists(out) then
    return out
  end
end

local function sibling_pdf()
  local name = vim.api.nvim_buf_get_name(0)
  if name == "" then
    return nil
  end
  local pdf = vim.fn.fnamemodify(name, ":r") .. ".pdf"
  if pdf ~= name and M.exists(pdf) then
    return pdf
  end
end

local function find_pdfs()
  local found = vim.fs.find(function(name)
    return name:lower():match("%.pdf$") ~= nil
  end, { path = vim.uv.cwd(), limit = 200, type = "file" })
  table.sort(found)
  return found
end

--- Resolve the PDF to act on, then call cb(path). Order: a PDF buffer, the oil
--- entry under the cursor, the file vimtex built, a same-named sibling, then a
--- picker over PDFs below the working directory.
function M.target(state, cb)
  local name = vim.api.nvim_buf_get_name(0)
  local path = vim.b.pdf_path
    or (state.is_pdf(name) and M.exists(name) and name)
    or oil_pdf(state.is_pdf)
    or vimtex_pdf()
    or sibling_pdf()
  if path then
    path = vim.fn.fnamemodify(path, ":p")
    state.last = path
    return cb(path)
  end
  M.pick(state, "PDF", function(p)
    state.last = vim.fn.fnamemodify(p, ":p")
    cb(state.last)
  end)
end

--- Pick any PDF below the working directory (or type a path if there are none).
function M.pick(state, prompt, cb)
  local pdfs = find_pdfs()
  if #pdfs == 0 then
    return M.input(prompt .. " file: ", state.last or "", "file", function(v)
      v = vim.fn.expand(v)
      if M.exists(v) then
        cb(vim.fn.fnamemodify(v, ":p"))
      else
        state.notify("no such file: " .. v, vim.log.levels.ERROR)
      end
    end)
  end
  M.select(pdfs, {
    prompt = prompt,
    format_item = function(p)
      return vim.fn.fnamemodify(p, ":~:.")
    end,
  }, cb)
end

return M
