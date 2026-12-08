-- pdf.actions_edit — mark up, page-organisation, and form-editing actions.
local core = require("pdf.core")

local function pdf_cmd(args, label, opts)
  opts = opts or {}
  opts.label = label
  core.exec("pdf", args, opts)
end

local function split_words(s)
  local out = {}
  for w in s:gmatch("%S+") do
    out[#out + 1] = w
  end
  return out
end

local function state_image()
  local p = (vim.env.XDG_DATA_HOME or (vim.env.HOME .. "/.local/share")) .. "/dots/pdfsign/signature.png"
  return vim.uv.fs_stat(p) and p or ""
end

--- Export JSON next to the cache, open it for editing, and apply it on every :w.
local function edit_json(pdf, export_args, apply_args, label, hint)
  local dir = vim.fn.stdpath("cache") .. "/pdf"
  vim.fn.mkdir(dir, "p")
  local json = ("%s/%s.%s.json"):format(dir, vim.fn.fnamemodify(pdf, ":t:r"), (label:gsub("%s+", "-")))
  vim.uv.fs_unlink(json)
  local argv = vim.list_extend({}, export_args)
  vim.list_extend(argv, { "-o", json })
  core.run("pdf", argv, {}, function(res)
    if res.code ~= 0 or not vim.uv.fs_stat(json) then
      return core.notify(vim.trim(res.stderr ~= "" and res.stderr or res.stdout), vim.log.levels.ERROR)
    end
    vim.cmd("botright split " .. vim.fn.fnameescape(json))
    local buf = vim.api.nvim_get_current_buf()
    core.notify(hint)
    local group = vim.api.nvim_create_augroup("dots_pdf_json_" .. buf, { clear = true })
    vim.api.nvim_create_autocmd("BufWritePost", {
      group = group,
      buffer = buf,
      callback = function()
        pdf_cmd(apply_args(json), label)
      end,
    })
  end)
end

local function mark(kind, label, default_color)
  return function(pdf, sel)
    local function go(term)
      pdf_cmd({ kind, pdf, "--", term, default_color, "all" }, label)
    end
    if sel then
      go(sel)
    else
      core.input(label .. " text: ", "", nil, function(t)
        if t ~= "" then
          go(t)
        end
      end)
    end
  end
end

local function anchor_only(v)
  return v.anchor == ""
end

local function coord_fields(y_default)
  return {
    { key = "page", prompt = "Page: ", default = "1", when = anchor_only },
    { key = "x", prompt = "x (points from left): ", default = "72", when = anchor_only },
    { key = "y", prompt = "y (points from bottom): ", default = y_default, when = anchor_only },
  }
end

local COLORS = { "yellow", "green", "blue", "pink", "orange", "red", "purple" }

return {
  -- mark up
  { id = "highlight", label = "Highlight", run = mark("highlight", "highlight", "yellow") },
  { id = "underline", label = "Underline", run = mark("underline", "underline", "blue") },
  { id = "strike", label = "Strike through", run = mark("strike", "strike through", "red") },
  { id = "squiggly", label = "Squiggly underline", run = mark("squiggly", "squiggly underline", "red") },
  {
    id = "highlight-colour",
    label = "Highlight (choose colour)",
    run = function(pdf, sel)
      local function go(term)
        core.select(COLORS, { prompt = "Colour" }, function(c)
          pdf_cmd({ "highlight", pdf, "--", term, c, "all" }, "highlight")
        end)
      end
      if sel then
        go(sel)
      else
        core.input("Highlight text: ", "", nil, function(t)
          if t ~= "" then
            go(t)
          end
        end)
      end
    end,
  },
  {
    id = "note",
    label = "Add sticky note",
    run = function(pdf)
      core.ask({
        { key = "page", prompt = "Page: ", default = "1" },
        { key = "x", prompt = "x (points from left): ", default = "72" },
        { key = "y", prompt = "y (points from bottom): ", default = "700" },
        { key = "text", prompt = "Note: " },
      }, function(v)
        pdf_cmd({ "note", pdf, "--", v.page, v.x, v.y, v.text }, "note")
      end)
    end,
  },
  {
    id = "fill",
    label = "Add text (fill & sign)",
    run = function(pdf, sel)
      local fields = { { key = "anchor", prompt = "Place after text (empty = coordinates): ", default = sel or "" } }
      vim.list_extend(fields, coord_fields("700"))
      vim.list_extend(fields, {
        { key = "size", prompt = "Font size: ", default = "11" },
        { key = "text", prompt = "Text: " },
      })
      core.ask(fields, function(v)
        if v.text == "" then
          return
        end
        if v.anchor ~= "" then
          pdf_cmd({ "text-add", pdf, "--", "--after", v.anchor, v.size, v.text }, "text added")
        else
          pdf_cmd({ "text-add", pdf, "--", v.page, v.x, v.y, v.size, v.text }, "text added")
        end
      end)
    end,
  },
  {
    id = "image",
    label = "Place image / ink signature",
    run = function(pdf, sel)
      local fields = {
        { key = "img", prompt = "Image (png/jpg): ", default = state_image(), completion = "file" },
        { key = "anchor", prompt = "Place after text (empty = coordinates): ", default = sel or "" },
      }
      vim.list_extend(fields, coord_fields("100"))
      fields[#fields + 1] = { key = "width", prompt = "Width (points): ", default = "150" }
      core.ask(fields, function(v)
        local img = vim.fn.expand(v.img)
        if v.anchor ~= "" then
          pdf_cmd({ "image", pdf, img, "--", "--after", v.anchor, v.width }, "image placed")
        else
          pdf_cmd({ "image", pdf, img, v.page, v.x, v.y, v.width }, "image placed")
        end
      end)
    end,
  },
  {
    id = "redact",
    label = "Redact (permanently remove text)",
    run = function(pdf, sel)
      local function go(term)
        local choice = vim.fn.confirm(
          ("Permanently remove “%s” everywhere?\n(written to a new file; the original is untouched)"):format(term),
          "&Redact\n&Cancel",
          2
        )
        if choice == 1 then
          pdf_cmd({ "redact", pdf, "--text", "--", term }, "redacted")
        end
      end
      if sel then
        go(sel)
      else
        core.input("Redact text: ", "", nil, function(t)
          if t ~= "" then
            go(t)
          end
        end)
      end
    end,
  },

  -- organise
  {
    id = "merge",
    label = "Merge PDFs",
    run = function(pdf)
      core.input("PDFs to merge, in order: ", pdf .. " ", "file", function(v)
        local files = split_words(v)
        if #files < 2 then
          return core.notify("need at least two files", vim.log.levels.WARN)
        end
        local args = { "merge" }
        vim.list_extend(args, vim.tbl_map(vim.fn.expand, files))
        pdf_cmd(args, "merged")
      end)
    end,
  },
  { id = "extract", label = "Extract pages", run = function(pdf) core.input("Pages to keep (1-3,5,z): ", "", nil, function(r) pdf_cmd({ "extract", pdf, r }, "extracted") end) end },
  { id = "delete", label = "Delete pages", run = function(pdf) core.input("Pages to delete (2,4-5): ", "", nil, function(r) pdf_cmd({ "delete", pdf, r }, "pages deleted") end) end },
  { id = "reorder", label = "Reorder pages", run = function(pdf) core.input("New order (3,1,2,4-z): ", "", nil, function(r) pdf_cmd({ "reorder", pdf, r }, "reordered") end) end },
  {
    id = "rotate",
    label = "Rotate pages",
    run = function(pdf)
      core.ask({
        { key = "deg", prompt = "Rotate", choices = { "90", "180", "270" } },
        { key = "range", prompt = "Pages (empty = all): ", default = "" },
      }, function(v)
        local args = { "rotate", pdf, v.deg }
        if v.range ~= "" then
          args[#args + 1] = v.range
        end
        pdf_cmd(args, "rotated")
      end)
    end,
  },
  { id = "split", label = "Split into separate files", run = function(pdf) core.input("Pages per file: ", "1", nil, function(n) pdf_cmd({ "split", pdf, n }, "split", { view = false }) end) end },
  { id = "crop", label = "Crop pages", run = function(pdf) core.input("Crop ('20' = 20 mm margin, '[x1 y1 x2 y2]' = box): ", "20", nil, function(d) pdf_cmd({ "crop", pdf, d }, "cropped") end) end },
  { id = "number", label = "Add page numbers", run = function(pdf) core.input("Format: ", "Page %p of %P", nil, function(f) pdf_cmd({ "number", pdf, "--", f }, "numbered") end) end },
  { id = "watermark", label = "Add watermark", run = function(pdf) core.input("Watermark text: ", "CONFIDENTIAL", nil, function(t) pdf_cmd({ "watermark", pdf, "--", t }, "watermarked") end) end },

  -- forms
  {
    id = "form",
    label = "Fill form fields (edit JSON, :w to apply)",
    run = function(pdf)
      edit_json(pdf, { "form", "export", pdf, "--force" }, function(json)
        return { "form", "fill", pdf, json }
      end, "form filled", "Edit the values, then :w to write a filled copy")
    end,
  },
  { id = "flatten", label = "Flatten forms & annotations", run = function(pdf) pdf_cmd({ "flatten", pdf }, "flattened") end },
  {
    id = "bookmarks",
    label = "Edit bookmarks (JSON, :w to apply)",
    run = function(pdf)
      edit_json(pdf, { "bookmarks", "export", pdf, "--force" }, function(json)
        return { "bookmarks", "import", pdf, json }
      end, "bookmarks set", "Edit the outline, then :w to write a copy with these bookmarks")
    end,
  },
}
