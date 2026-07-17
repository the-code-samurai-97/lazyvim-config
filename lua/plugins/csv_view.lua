local M = {}

-- Format a number, trimming trailing zeros but keeping reasonable precision
local function fmt_num(n)
  if n == math.floor(n) and math.abs(n) < 1e15 then
    return string.format("%d", n)
  end
  return (string.format("%.4f", n):gsub("0+$", ""):gsub("%.$", ""))
end

--- Compute per-column statistics for a csvview-enabled buffer
---@param bufnr integer
---@return CsvViewColStats[]|nil stats
---@return string? err
function M.compute_stats(bufnr)
  local csvview = require("csvview")
  if not csvview.is_enabled(bufnr) then
    return nil, "csvview is not enabled for this buffer."
  end

  local view = require("csvview.view").get(bufnr)
  local metrics = view.metrics
  local ncols = metrics:column_count()
  local nrows = metrics:row_count_logical()
  local header_lnum = view.header_lnum

  local function cell_text(range)
    -- start_row/end_row from csvview are 1-indexed line numbers;
    -- nvim_buf_get_text expects 0-indexed rows.
    local ok, lines = pcall(
      vim.api.nvim_buf_get_text,
      bufnr,
      range.start_row - 1,
      range.start_col,
      range.end_row - 1,
      range.end_col,
      {}
    )
    if not ok then
      return ""
    end
    return vim.trim(table.concat(lines, "\n"))
  end

  ---@class CsvViewColStats
  ---@field name string
  ---@field count integer non-blank cell count
  ---@field blanks integer
  ---@field numeric_count integer
  ---@field min number?
  ---@field max number?
  ---@field mean number?
  ---@field median number?
  ---@field stddev number?
  ---@field unique_count integer
  ---@field mode string?
  ---@field mode_count integer
  local cols = {}
  for i = 1, ncols do
    cols[i] = {
      name = "Col " .. i,
      count = 0,
      blanks = 0,
      numeric_count = 0,
      sum = 0,
      min = nil,
      max = nil,
      _values = {},
      _uniques = {},
    }
  end

  -- Header names
  if header_lnum then
    local ok, fields = pcall(function()
      return metrics:get_logical_row_fields({ lnum = header_lnum })
    end)
    if ok then
      for i, range in ipairs(fields) do
        if cols[i] then
          local text = cell_text(range)
          if text ~= "" then
            cols[i].name = text
          end
        end
      end
    end
  end

  -- Data rows
  for row_idx = 1, nrows do
    local lnum = metrics:get_physical_line_number(row_idx)
    if lnum and lnum ~= header_lnum then
      local ok, fields = pcall(function()
        return metrics:get_logical_row_fields({ row_idx = row_idx })
      end)
      if ok then
        for col_idx, range in ipairs(fields) do
          local col = cols[col_idx]
          if col then
            local text = cell_text(range)
            if text == "" then
              col.blanks = col.blanks + 1
            else
              col.count = col.count + 1
              local num = tonumber(text)
              if num then
                col.numeric_count = col.numeric_count + 1
                col.sum = col.sum + num
                col.min = col.min and math.min(col.min, num) or num
                col.max = col.max and math.max(col.max, num) or num
                table.insert(col._values, num)
              else
                -- Cap tracked uniques to avoid unbounded memory on huge files
                if vim.tbl_count(col._uniques) < 5000 then
                  col._uniques[text] = (col._uniques[text] or 0) + 1
                end
              end
            end
          end
        end
      end
    end
  end

  -- Finalize aggregates
  for _, col in ipairs(cols) do
    if col.numeric_count > 0 then
      col.mean = col.sum / col.numeric_count
      table.sort(col._values)
      local n = #col._values
      if n % 2 == 1 then
        col.median = col._values[(n + 1) / 2]
      else
        col.median = (col._values[n / 2] + col._values[n / 2 + 1]) / 2
      end
      local variance = 0
      for _, v in ipairs(col._values) do
        variance = variance + (v - col.mean) ^ 2
      end
      col.stddev = math.sqrt(variance / n)
    end

    local top_val, top_count = nil, 0
    for v, c in pairs(col._uniques) do
      if c > top_count then
        top_val, top_count = v, c
      end
    end
    col.mode = top_val
    col.mode_count = top_count
    col.unique_count = vim.tbl_count(col._uniques)
    col._values = nil
    col._uniques = nil
  end

  return cols
end

--- Render the stats table into a floating window
---@param bufnr integer
function M.show_stats(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local cols, err = M.compute_stats(bufnr)
  if not cols then
    vim.notify("csvview: " .. err, vim.log.levels.WARN)
    return
  end

  local HL = require("csvview.config").highlights

  local headers = { "Col", "Count", "Blank", "Unique", "Min", "Max", "Mean", "Median", "StdDev", "Mode" }
  local rows = {}
  for _, col in ipairs(cols) do
    local is_numeric = col.numeric_count > 0 and col.numeric_count >= col.count * 0.5
    local row
    if is_numeric then
      row = {
        col.name,
        tostring(col.count),
        tostring(col.blanks),
        "-",
        fmt_num(col.min),
        fmt_num(col.max),
        fmt_num(col.mean),
        fmt_num(col.median),
        fmt_num(col.stddev),
        "-",
      }
    else
      row = {
        col.name,
        tostring(col.count),
        tostring(col.blanks),
        tostring(col.unique_count),
        "-",
        "-",
        "-",
        "-",
        "-",
        col.mode and string.format("%s (x%d)", col.mode, col.mode_count) or "-",
      }
    end
    table.insert(rows, row)
  end

  -- Compute column widths
  local widths = {}
  for i, h in ipairs(headers) do
    widths[i] = vim.api.nvim_strwidth(h)
  end
  for _, row in ipairs(rows) do
    for i, v in ipairs(row) do
      widths[i] = math.max(widths[i], vim.api.nvim_strwidth(v))
    end
  end

  local function pad(s, w)
    return s .. string.rep(" ", w - vim.api.nvim_strwidth(s))
  end

  local sep = "  "
  local lines = {}
  local header_line_idx

  local title = string.format("Column Statistics  (%d columns)", #cols)
  table.insert(lines, title)
  table.insert(lines, "")

  local header_parts = {}
  for i, h in ipairs(headers) do
    table.insert(header_parts, pad(h, widths[i]))
  end
  local header_line = table.concat(header_parts, sep)
  table.insert(lines, header_line)
  header_line_idx = #lines

  local total_width = vim.api.nvim_strwidth(header_line)
  table.insert(lines, string.rep("─", total_width))

  for _, row in ipairs(rows) do
    local parts = {}
    for i, v in ipairs(row) do
      table.insert(parts, pad(v, widths[i]))
    end
    table.insert(lines, table.concat(parts, sep))
  end

  -- Create buffer
  local infobuf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(infobuf, 0, -1, false, lines)

  local ns = vim.api.nvim_create_namespace("csvview_stats")
  vim.api.nvim_buf_set_extmark(infobuf, ns, 0, 0, { end_col = #title, hl_group = HL.InfoSection })
  vim.api.nvim_buf_set_extmark(
    infobuf,
    ns,
    header_line_idx - 1,
    0,
    { end_col = #header_line, hl_group = HL.InfoTableHeader }
  )

  vim.bo[infobuf].modifiable = false
  vim.bo[infobuf].bufhidden = "wipe"
  vim.bo[infobuf].filetype = "csvview-info"

  local width = math.min(math.max(total_width + 4, 40), math.floor(vim.o.columns * 0.9))
  local height = math.min(math.floor(vim.o.lines * 0.7), #lines + 4)
  local col = math.floor((vim.o.columns - width) / 2)
  local row = math.floor((vim.o.lines - height) / 2)

  local win = vim.api.nvim_open_win(infobuf, true, {
    relative = "editor",
    width = width,
    height = height,
    col = col,
    row = row,
    style = "minimal",
    border = "rounded",
    title = " CsvView Stats ",
    title_pos = "center",
  })

  vim.api.nvim_set_option_value("wrap", false, { win = win })
  vim.api.nvim_set_option_value(
    "winhl",
    "Normal:NormalFloat,FloatBorder:FloatBorder,FloatTitle:CsvViewInfoTitle",
    { win = win }
  )
  vim.api.nvim_set_option_value("winfixbuf", true, { win = win })

  for _, key in ipairs({ "q", "<Esc>" }) do
    vim.keymap.set("n", key, function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
    end, { buffer = infobuf, nowait = true })
  end
end

-- New standalone command: CsvViewStats.
-- Registered here (at file-load time, independent of the plugin's own
-- config/opts) so the original csvview.nvim setup below is left untouched.
vim.api.nvim_create_user_command("CsvViewStats", function()
  M.show_stats(vim.api.nvim_get_current_buf())
end, {
  desc = "[csvview] Show per-column statistics (min/max/mean/median/stddev)",
})

return {
  {
    "hat0uma/csvview.nvim",
    ft = { "csv" },
    event = "BufReadPre *.csv",
    cmd = { "CsvViewEnable", "CsvViewDisable", "CsvViewToggle" },
    opts = {
      col_sep = ",", -- Use '|' as the column separator
      auto_format = true, -- Automatically format CSV on open
      header = true, -- Treat first row as header
      trim_whitespace = true, -- Trim whitespace from cells
      display_mode = "border", -- Set display mode as borde
      parser = { comments = { "#", "//" } }, -- Support comments
      keymaps = {
        -- Text objects for selecting fields
        textobject_field_inner = { "if", mode = { "o", "x" } },
        textobject_field_outer = { "af", mode = { "o", "x" } },
        -- Excel-like navigation
        jump_next_field_end = { "<Tab>", mode = { "n", "v" } },
        jump_prev_field_end = { "<S-Tab>", mode = { "n", "v" } },
        jump_next_row = { "<Enter>", mode = { "n", "v" } },
        jump_prev_row = { "<S-Enter>", mode = { "n", "v" } },
      },
    },
    keys = {
      -- { "<leader>cv", "<cmd>CsvViewEnable display_mode=border<cr>", desc = "CSV View" },
      -- { "<leader>cr", "<cmd>CsvViewDisable<cr>", desc = "CSV Reset" },
      { "<leader>cs", "<cmd>CsvViewStats<cr>", desc = "CSV Column Stats", ft = "csv" },
    },
  },
}
