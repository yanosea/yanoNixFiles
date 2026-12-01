-- show scrollbar in neovim
return {
	{
		"petertriho/nvim-scrollbar",
		lazy = true,
		event = { "BufReadPost", "BufNewFile" },
		config = function()
			-- nvim-scrollbar config
			require("scrollbar").setup({
				set_highlights = true,
				exclude = {
					buftypes = {
						"nofile",
						"terminal",
					},
					filetypes = {
						"cmp_docs",
						"cmp_menu",
						"DressingInput",
						"dropbar_menu",
						"dropbar_menu_fzf",
						"noice",
						"prompt",
						"TelescopePrompt",
					},
				},
				providers = {
					cursor = true,
					diagnostic = true,
					gitsigns = false, -- Requires gitsigns
				},
				marks = {
					Cursor = {
						text = "•",
						priority = 0,
						highlight = "Normal",
					},
					Search = {
						text = { "-", "=" },
						priority = 1,
						highlight = "Search",
					},
					Error = {
						text = { "-", "=" },
						priority = 2,
						highlight = "DiagnosticVirtualTextError",
					},
					Warn = {
						text = { "-", "=" },
						priority = 3,
						highlight = "DiagnosticVirtualTextWarn",
					},
					Info = {
						text = { "-", "=" },
						priority = 4,
						highlight = "DiagnosticVirtualTextInfo",
					},
					Hint = {
						text = { "-", "=" },
						priority = 5,
						highlight = "DiagnosticVirtualTextHint",
					},
					Misc = {
						text = { "-", "=" },
						priority = 6,
						highlight = "Normal",
					},
					GitAdd = {
						text = "┆",
						priority = 7,
						highlight = "GitSignsAdd",
					},
					GitChange = {
						text = "┆",
						priority = 7,
						highlight = "GitSignsChange",
					},
					GitDelete = {
						text = "▁",
						priority = 7,
						highlight = "GitSignsDelete",
					},
				},
				scrollbar = {
					show = true,
					visibility = "all",
					unit = "screenline", -- count closed folds and wrapped lines
					max_lines = false, -- disables if no. of lines in buffer exceeds this
					hide_if_all_visible = false, -- Hides everything if all lines are visible
					throttle_ms = 100,
					thumb = {
						text = " ",
						blend = 30, -- Integer between 0 and 100. 0 for fully opaque and 100 to full transparent. Defaults to 30.
						highlight = "CursorColumn",
						hide_if_all_visible = true, -- Hides thumb if all lines are visible
					},
				},
			})
		end,
	},
}
