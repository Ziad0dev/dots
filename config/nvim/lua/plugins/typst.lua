
local function client()
  return vim.lsp.get_clients({ bufnr = 0, name = "tinymist" })[1]
end

local function preview_start()
  local c = client()
  if not c then
    vim.notify("tinymist is not attached to this buffer", vim.log.levels.WARN)
    return
  end
  c:exec_cmd({
    command = "tinymist.doStartPreview",
    arguments = { { "--open", vim.api.nvim_buf_get_name(0) } },
  }, { bufnr = 0 })
end

local function preview_stop()
  local c = client()
  if c then
    c:exec_cmd({ command = "tinymist.doKillPreview", arguments = {} }, { bufnr = 0 })
  end
end

local function compile_once()
  local file = vim.api.nvim_buf_get_name(0)
  if file == "" then
    vim.notify("Buffer has no file name", vim.log.levels.WARN, { title = "Typst" })
    return
  end
  -- avoid shell expansion of `%` (breaks on spaces/metacharacters in filenames)
  vim.system({ "typst", "compile", file }, { text = true }, vim.schedule_wrap(function(res)
    if res.code ~= 0 then
      local msg = vim.trim((res.stderr ~= "" and res.stderr) or res.stdout or "typst compile failed")
      vim.notify(msg, vim.log.levels.ERROR, { title = "Typst" })
    else
      vim.notify("Compiled " .. vim.fn.fnamemodify(file, ":t"), vim.log.levels.INFO, { title = "Typst" })
    end
  end))
end

vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("reaper_typst", { clear = true }),
  pattern = "typst",
  callback = function(ev)
    vim.opt_local.spell = true
    vim.opt_local.wrap = true
    vim.opt_local.linebreak = true
    local function m(keys, fn, desc)
      vim.keymap.set("n", keys, fn, { buffer = ev.buf, desc = "Typst: " .. desc })
    end
    m("<leader>dp", preview_start, "Start preview")
    m("<leader>dP", preview_stop, "Stop preview")
    m("<leader>dc", compile_once, "Compile once")
    m("<leader>df", function()
      vim.lsp.buf.format({ name = "tinymist" })
    end, "Format")
  end,
})

vim.filetype.add({ extension = { typ = "typst" } })

return {}
