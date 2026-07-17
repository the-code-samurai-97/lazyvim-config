-- Floating ripgrep (rg) search bound to `f`.
-- Live-greps the CURRENT buffer with rg, re-running on every keystroke,
-- inside a centered rounded floating window with a split preview.
--
-- NOTE: fzf-lua is loaded eagerly (lazy = false), so we do NOT use lazy's
-- `keys` spec here -- that would leave an unresolved lazy-load stub and `f`
-- would fall back to the native "find char" motion. Instead we set a real
-- keymap on the VeryLazy event, which runs after fzf-lua (and leap) are ready.

-- Shared floating-window options for the rg picker.
local float_opts = {
  winopts = {
    height = 0.8,
    width = 0.9,
    row = 0.5,
    col = 0.5,
    border = "rounded",
    preview = {
      vertical = "down:50%",
      horizontal = "right:50%",
    },
  },
  fzf_opts = {
    ["--layout"] = "default",
    ["--info"] = "inline",
  },
}

return {
  "ibhagwan/fzf-lua",
  init = function()
    vim.api.nvim_create_autocmd("User", {
      pattern = "VeryLazy",
      callback = function()
        vim.keymap.set("n", "<C-f>", function()
          require("fzf-lua").lgrep_curbuf(float_opts)
        end, { desc = "Live grep current buffer (rg, floating)", silent = true })
      end,
    })
  end,
}
