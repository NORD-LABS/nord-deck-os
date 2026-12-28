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
      set(0, "Normal", { bg = "#131A12", fg = "#F3F5ED" })
      set(0, "NormalFloat", { bg = "#20291B", fg = "#F3F5ED" })
      set(0, "Comment", { fg = "#84966A", italic = true })
      set(0, "Function", { fg = "#D5E2B4" })
      set(0, "Keyword", { fg = "#B59BC4" })
      set(0, "String", { fg = "#A3C985" })
      set(0, "Number", { fg = "#E6C775" })
      set(0, "Type", { fg = "#8AB8A8" })
      set(0, "Error", { fg = "#E57373" })
      set(0, "Visual", { bg = "#36432F" })
      set(0, "CursorLine", { bg = "#20291B" })
    end,
  },
}
