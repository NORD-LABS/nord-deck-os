-- NØRD theme for Neovim (LazyVim)
-- Uses the built-in habamax scheme with NØRD accents applied via
-- highlight overrides. Self-contained: no external plugin required.
return {
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "habamax",
    },
  },
  {
    "nvim-lua/plenary.nvim",
    priority = 1000,
    config = function()
      local set = vim.api.nvim_set_hl
      set(0, "Normal", { bg = "#0A1628", fg = "#F2F6FC" })
      set(0, "NormalFloat", { bg = "#12233D", fg = "#F2F6FC" })
      set(0, "Comment", { fg = "#8FA3C4", italic = true })
      set(0, "Function", { fg = "#5C96FF" })
      set(0, "Keyword", { fg = "#B388FF" })
      set(0, "String", { fg = "#4ADE80" })
      set(0, "Number", { fg = "#FFC53D" })
      set(0, "Type", { fg = "#3FD6E0" })
      set(0, "Error", { fg = "#FF5C6C" })
      set(0, "Visual", { bg = "#16324F" })
      set(0, "CursorLine", { bg = "#12233D" })
    end,
  },
}
