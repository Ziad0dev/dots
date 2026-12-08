-- pdf.actions_inspect — viewer, signing, read/search, and document actions.
local core = require("pdf.core")
local sign = require("pdf.sign")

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

local LOCK_CHOICES = {
  "Password only",
  "No printing",
  "No copying",
  "No modification",
  "No printing, copying or modification",
}
local LOCK_FLAGS = {
  ["Password only"] = {},
  ["No printing"] = { "--no-print" },
  ["No copying"] = { "--no-copy" },
  ["No modification"] = { "--no-modify" },
  ["No printing, copying or modification"] = { "--no-print", "--no-copy", "--no-modify" },
}

local function run_grep(pdf)
  core.input("Search: ", "", nil, function(pat)
    if pat == "" then
      return
    end
    core.run("pdf", { "grep", pdf, "--", pat }, {}, function(res)
      local hits = {}
      for line in (res.stdout or ""):gmatch("[^\r\n]+") do
        local page, text = line:match("^(%d+):(.*)$")
        if page then
          hits[#hits + 1] = { page = tonumber(page), text = vim.trim(text) }
        end
      end
      if #hits == 0 then
        return core.notify("no match for " .. pat, vim.log.levels.WARN)
      end
      core.select(hits, {
        prompt = ("%d match(es)"):format(#hits),
        format_item = function(h)
          return ("p.%-3d %s"):format(h.page, h.text)
        end,
      }, function(h)
        core.view(pdf, h.page)
      end)
    end)
  end)
end

local function run_compare(pdf)
  if vim.fn.executable("pdftotext") == 0 then
    return core.notify("pdftotext (poppler-utils) is not installed", vim.log.levels.ERROR)
  end
  core.pick("Compare with", function(other)
    local dir = vim.fn.stdpath("cache") .. "/pdf"
    vim.fn.mkdir(dir, "p")
    local a = dir .. "/a-" .. vim.fn.fnamemodify(pdf, ":t") .. ".txt"
    local b = dir .. "/b-" .. vim.fn.fnamemodify(other, ":t") .. ".txt"
    -- bounded: a huge or hostile PDF must not freeze the editor
    for _, pair in ipairs({ { pdf, a }, { other, b } }) do
      local res = vim.system({ "pdftotext", "-layout", pair[1], pair[2] }, { text = true, timeout = 15000 }):wait()
      if res.code ~= 0 then
        local msg = res.code == 124 and "pdftotext timed out after 15s" or vim.trim(res.stderr or "")
        return core.notify("compare failed: " .. msg, vim.log.levels.ERROR)
      end
    end
    vim.cmd("tabnew " .. vim.fn.fnameescape(a))
    vim.cmd("vert diffsplit " .. vim.fn.fnameescape(b))
  end)
end

local head = {
  { id = "view", label = "Open in viewer", run = function(pdf) core.view(pdf) end },
  -- signing
  { id = "sign", label = "Sign (digital signature)", run = function(pdf, sel) sign.sign(pdf, sel) end },
  { id = "verify", label = "Verify signatures", run = function(pdf) sign.verify(pdf) end },
  { id = "sign-image", label = "Set handwritten signature image", run = function() sign.image() end },
  { id = "sign-setup", label = "Create signing certificate", run = function() sign.init() end },
  { id = "sign-import", label = "Import a real certificate (.p12)", run = function() sign.import() end },
  { id = "sign-status", label = "Show signing identity", run = function() sign.status() end },
  -- read
  {
    id = "info",
    label = "Document info, signatures, forms",
    run = function(pdf) core.show("pdf", { "info", pdf }, "info: " .. vim.fn.fnamemodify(pdf, ":t")) end,
  },
  {
    id = "text",
    label = "Read as text (selectable)",
    run = function(pdf)
      core.skip_view = true
      vim.cmd("vsplit " .. vim.fn.fnameescape(pdf))
    end,
  },
  { id = "grep", label = "Search text", run = run_grep },
  { id = "compare", label = "Compare with another PDF (diff)", run = run_compare },
}

local tail = {
  -- document
  {
    id = "compress",
    label = "Compress",
    run = function(pdf)
      core.select({ "screen", "ebook", "printer", "prepress" }, { prompt = "Quality (screen = smallest)" }, function(l)
        pdf_cmd({ "compress", pdf, l }, "compressed")
      end)
    end,
  },
  { id = "optimize", label = "Optimise for web", run = function(pdf) pdf_cmd({ "optimize", pdf }, "optimised") end },
  {
    id = "ocr",
    label = "OCR (make scans searchable)",
    run = function(pdf)
      core.notify("running OCR…")
      pdf_cmd({ "ocr", pdf }, "ocr done")
    end,
  },
  {
    id = "lock",
    label = "Password-protect",
    run = function(pdf)
      core.select(LOCK_CHOICES, { prompt = "Restrictions" }, function(r)
        local pass = vim.fn.inputsecret("Password to open the file (empty = none): ")
        local args = { "encrypt", pdf }
        vim.list_extend(args, LOCK_FLAGS[r])
        pdf_cmd(args, "locked", { env = { DOTS_PDF_PASS = pass } })
      end)
    end,
  },
  {
    id = "unlock",
    label = "Remove password",
    run = function(pdf)
      local pass = vim.fn.inputsecret("Password: ")
      pdf_cmd({ "decrypt", pdf }, "unlocked", { env = { DOTS_PDF_PASS = pass } })
    end,
  },
  {
    id = "meta",
    label = "Edit metadata",
    run = function(pdf)
      core.select({ "Title", "Author", "Subject", "Keywords", "Strip all metadata" }, { prompt = "Field" }, function(f)
        if f:match("^Strip") then
          return pdf_cmd({ "meta", pdf, "--strip" }, "metadata stripped")
        end
        core.input(f .. ": ", "", nil, function(v)
          pdf_cmd({ "meta", pdf, f .. "=" .. v }, "metadata set")
        end)
      end)
    end,
  },
  {
    id = "attach",
    label = "Attachments (add / list / extract)",
    run = function(pdf)
      core.select({ "add", "list", "extract" }, { prompt = "Attachments" }, function(what)
        if what == "list" then
          core.show("pdf", { "attach", "list", pdf }, "attachments")
        elseif what == "extract" then
          pdf_cmd({ "attach", "extract", pdf }, "extracted", { view = false })
        else
          core.input("Files to attach: ", "", "file", function(v)
            local args = { "attach", "add", pdf }
            vim.list_extend(args, vim.tbl_map(vim.fn.expand, split_words(v)))
            pdf_cmd(args, "attached")
          end)
        end
      end)
    end,
  },
  -- convert
  {
    id = "to-images",
    label = "Export pages as images",
    run = function(pdf)
      core.select({ "png", "jpg" }, { prompt = "Format" }, function(fmt)
        core.input("DPI: ", "150", nil, function(dpi)
          pdf_cmd({ "to-images", pdf, fmt, dpi }, "exported", { view = false })
        end)
      end)
    end,
  },
  {
    id = "from-images",
    label = "Images → PDF",
    run = function()
      core.input("Images (space separated): ", "", "file", function(v)
        local args = { "from-images" }
        vim.list_extend(args, vim.tbl_map(vim.fn.expand, split_words(v)))
        pdf_cmd(args, "created")
      end)
    end,
  },
  {
    id = "from-office",
    label = "Word/Excel/PowerPoint → PDF (needs LibreOffice)",
    run = function()
      core.input("Document: ", "", "file", function(v)
        pdf_cmd({ "from-office", vim.fn.expand(v) }, "converted")
      end)
    end,
  },
  -- GUI handoff
  { id = "annotate", label = "Draw / ink annotate (Xournal++)", run = function(pdf) pdf_cmd({ "gui", "annotate", pdf }, "xournal++", { view = false }) end },
  { id = "arrange", label = "Arrange pages by drag & drop (PDF Arranger)", run = function(pdf) pdf_cmd({ "gui", "arrange", pdf }, "pdfarranger", { view = false }) end },
  { id = "edit", label = "Edit existing text/objects (LibreOffice Draw)", run = function(pdf) pdf_cmd({ "gui", "edit", pdf }, "libreoffice draw", { view = false }) end },
}

return { head = head, tail = tail }
