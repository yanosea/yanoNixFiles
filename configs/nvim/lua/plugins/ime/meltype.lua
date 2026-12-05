-- private repository; https with the git credential helper
return {
	{
		"yanosea/meltype.vim",
		name = "meltype.vim",
		lazy = false,
		build = "make",
		init = function()
			-- map <C-j> here so lualine shows the new state right away
			vim.g.meltype_default_mappings = 0
		end,
		config = function()
			vim.keymap.set("i", "<C-j>", function()
				vim.fn["meltype#toggle"]()
				if package.loaded.lualine then
					require("lualine").refresh({ place = { "statusline" } })
				end
			end, { silent = true, desc = "toggle meltype" })
		end,
	},
}
