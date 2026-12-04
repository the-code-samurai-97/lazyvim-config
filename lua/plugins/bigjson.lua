-- Big JSON files: pretty-print with `jq` and disable the expensive features
-- (treesitter, LSP, folds, undo, swap) that make Neovim choke on them.
--
-- * Threshold: vim.g.bigjson_threshold (bytes, default 512 KiB)
-- * :JqFilter {filter}  run a jq filter on the current file into a scratch buffer
--   e.g. `:JqFilter .items[0]` or `:JqFilter keys`

local THRESHOLD = vim.g.bigjson_threshold or 512 * 1024
local group = vim.api.nvim_create_augroup("bigjson_jq", { clear = true })

local function is_big(path)
  local stat = vim.uv.fs_stat(path)
  return stat and stat.type == "file" and stat.size > THRESHOLD
end

-- Before the file is read: turn off everything that scales badly with size.
vim.api.nvim_create_autocmd("BufReadPre", {
  group = group,
  pattern = { "*.json", "*.jsonc", "*.json5", "*.geojson", "*.jsonl", "*.ndjson" },
  callback = function(ev)
    local path = vim.api.nvim_buf_get_name(ev.buf)
    if not is_big(path) then
      return
    end
    vim.b[ev.buf].bigjson = true
    vim.bo[ev.buf].swapfile = false
    vim.bo[ev.buf].undolevels = -1
    vim.b[ev.buf].autoformat = false -- LazyVim: no format-on-save
    vim.b[ev.buf].minianimate_disable = true
    vim.opt_local.foldmethod = "manual"
    vim.opt_local.synmaxcol = 300
    vim.opt_local.spell = false
    vim.opt_local.wrap = false
  end,
})

-- After the file is read: pretty-print via jq.
vim.api.nvim_create_autocmd("BufReadPost", {
  group = group,
  pattern = "*",
  callback = function(ev)
    if not vim.b[ev.buf].bigjson then
      return
    end
    local path = vim.api.nvim_buf_get_name(ev.buf)
    if vim.fn.executable("jq") ~= 1 then
      vim.notify("bigjson: jq not found in PATH", vim.log.levels.WARN)
      return
    end

    local ft = vim.bo[ev.buf].filetype
    local jsonl = ft == "jsonl" or path:match("%.jsonl$") or path:match("%.ndjson$")
    -- JSON Lines is already one record per line; leave it alone.
    if not jsonl then
      local res = vim.system({ "jq", "--indent", "2", "." }, { text = true, stdin = vim.fn.readfile(path) }):wait()
      if res.code ~= 0 then
        vim.notify("bigjson: jq failed (invalid JSON?)\n" .. vim.trim(res.stderr or ""), vim.log.levels.WARN)
      else
        local lines = vim.split(res.stdout, "\n", { plain = true })
        if lines[#lines] == "" then
          lines[#lines] = nil
        end
        local ul = vim.bo[ev.buf].undolevels
        vim.bo[ev.buf].undolevels = -1
        vim.api.nvim_buf_set_lines(ev.buf, 0, -1, false, lines)
        vim.bo[ev.buf].undolevels = ul
        vim.bo[ev.buf].modified = false
        -- Don't let a save overwrite the original with the reformatted text.
        vim.bo[ev.buf].modifiable = false
        vim.bo[ev.buf].readonly = true
        vim.notify(("bigjson: formatted with jq (%d lines, read-only)"):format(#lines), vim.log.levels.INFO)
      end
    end
    pcall(vim.api.nvim_win_set_cursor, 0, { 1, 0 })
  end,
})

-- Stop treesitter / LSP on these buffers (runs after the FileType plugins).
vim.api.nvim_create_autocmd("FileType", {
  group = group,
  callback = function(ev)
    if vim.b[ev.buf].bigjson then
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(ev.buf) then
          pcall(vim.treesitter.stop, ev.buf)
        end
      end)
    end
  end,
})

vim.api.nvim_create_autocmd("LspAttach", {
  group = group,
  callback = function(ev)
    if vim.b[ev.buf].bigjson then
      vim.schedule(function()
        pcall(vim.lsp.buf_detach_client, ev.buf, ev.data.client_id)
      end)
    end
  end,
})

-- :JqFilter {filter} -> scratch buffer with jq output of the current file.
vim.api.nvim_create_user_command("JqFilter", function(opts)
  local path = vim.api.nvim_buf_get_name(0)
  if path == "" or vim.fn.filereadable(path) ~= 1 then
    return vim.notify("JqFilter: current buffer has no file on disk", vim.log.levels.WARN)
  end
  local filter = opts.args ~= "" and opts.args or "."
  local res = vim.system({ "jq", "--indent", "2", filter, path }, { text = true }):wait()
  if res.code ~= 0 then
    return vim.notify("jq: " .. vim.trim(res.stderr or ""), vim.log.levels.ERROR)
  end
  vim.cmd("vnew")
  local buf = vim.api.nvim_get_current_buf()
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(res.stdout, "\n", { plain = true }))
  vim.bo[buf].filetype = "json"
  vim.api.nvim_buf_set_name(buf, "jq://" .. filter)
end, { nargs = "?", desc = "Run a jq filter on the current file into a scratch buffer" })

-- Empty lazy.nvim spec; this file only registers autocmds/commands above.
return {}
