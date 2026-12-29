-- copilot cmp config
return {
	{
		"zbirenbaum/copilot-cmp",
		dependencies = { "zbirenbaum/copilot.lua" },
		lazy = true,
		event = { "InsertEnter", "CmdlineEnter" },
		-- enabled unless vim.g.copilot_enabled is explicitly false
		enabled = vim.g.copilot_enabled ~= false,
		config = function()
			-- copilot-cmp config
			require("copilot_cmp").setup({
				fix_pairs = true,
			})
		end,
	},
}
