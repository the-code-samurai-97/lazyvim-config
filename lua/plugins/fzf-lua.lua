return {
  {
    "nvim-telescope/telescope.nvim",
    enabled = false, -- Disable Telescope
  },
  {
    "ibhagwan/fzf-lua",
    lazy = false,
    dependencies = { "nvim-tree/nvim-web-devicons" }, -- Optional for icons
    config = function()
      local fzf_lua = require("fzf-lua")
      fzf_lua.setup({
        fzf_opts = {
          -- This forces exact matching globally for all fzf-lua pickers
          ["--exact"] = "",
          -- Ctrl+Left/Right for word movement in the query input
        },
        files = {
          -- Exclude deprecated directory from file search --follow --hidden
          fd_opts = "--no-ignore --exclude .git --exclude clangd --exclude bazel-bin --exclude bazel-out --exclude bazel-testlogs  --exclude deprecated ",
        },
        grep = {
          -- --no-ignore --hidden --follow
          rg_opts = "--column --line-number --no-heading --color=always --smart-case --max-columns=4096  --no-messages --glob=!deprecated/",
        },
        winopts = {
          -- Enable colors in the preview window
          preview = {
            syntax = true,
            syntax_limit_l = 0, -- syntax limit (lines), 0=nolimit
            syntax_limit_b = 1024 * 1024, -- syntax limit (bytes)
          },
        },
        previewers = {
          builtin = {
            -- Do not render images (png, jpg...) in the preview: it is slow for big files
            snacks_image = { enabled = false },
            extensions = {},
          },
        },
      })

      vim.keymap.set("n", "<leader>ff", "<cmd>FzfLua files<CR>", { desc = "Find files" })
      vim.keymap.set("n", "<leader>fg", "<cmd>FzfLua live_grep<CR>", { desc = "Live grep" })
      -- Leader fG: live grep INCLUDING gitignored files AND following symlinks
      vim.keymap.set("n", "<leader>sf", function()
        -- Get parent directory of current file
        local filepath = vim.api.nvim_buf_get_name(0)
        local parent = vim.fn.fnamemodify(filepath, ":h")
        fzf_lua.live_grep({ cwd = parent })
      end, { desc = "Live grep in parent folder" })
    end,
  },
}
