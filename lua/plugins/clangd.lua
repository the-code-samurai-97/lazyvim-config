return {
  "neovim/nvim-lspconfig",
  opts = {
    servers = {
      clangd = {
        cmd = {
          "clangd",
          "--background-index=false", -- index only opened files, not the whole project
          "--j=1",
          "--clang-tidy=true",
          "--header-insertion=never",
          "--completion-style=bundled",
          "--pch-storage=disk", -- save RAM at cost of speed
          "--malloc-trim",
          -- "--limit-results=20",
          -- "--memory-usage-limit=1024", -- hard cap in MB (clangd 16+ only)
        },
      },
    },
  },
}
