return {
  {
    "nvim-mini/mini.diff",
    init = function()
      vim.api.nvim_create_autocmd("User", {
        pattern = "MiniDiffUpdated",
        callback = function(ev)
          local buf = ev.buf
          -- Only auto-enable once per buffer so `go` still lets you toggle it off manually
          if vim.b[buf].minidiff_overlay_auto then
            return
          end
          local ok, diff = pcall(require, "mini.diff")
          local data = ok and diff.get_buf_data(buf)
          if data then
            vim.b[buf].minidiff_overlay_auto = true
            if not data.overlay then
              diff.toggle_overlay(buf)
            end
          end
        end,
      })
    end,
  },
}
