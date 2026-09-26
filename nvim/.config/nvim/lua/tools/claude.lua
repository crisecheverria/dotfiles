-- claudecode.nvim keymaps (setup in plugins.lua): the real Claude Code
-- WebSocket/MCP protocol server for this Neovim instance -- the same one
-- the official VS Code/JetBrains extensions speak, so this session sees
-- open buffers, selections and diagnostics, and understands @-mentions of
-- files already open in Neovim.
--
-- <C-l> toggles show/hide (not <leader>a...: typing a bare `a` enters
-- insert mode, too easy to fire by accident) -- <cmd>ClaudeCode<cr> already
-- toggles either way, so one key covers both directions.
--
-- Switching between whole per-project Neovim sessions (each with its own
-- claudecode.nvim IDE session) is servery.nvim's job, bound to <C-f> --
-- see plugins.lua and keymaps.lua.
--
-- Contributes: keymaps.

return {
	keymaps = {
		{ { "n" }, "<C-l>", "<cmd>ClaudeCode<cr>", { desc = "Claude: show/hide IDE session" } },
		{ { "n" }, "<leader>af", "<cmd>ClaudeCodeFocus<cr>", { desc = "Claude: focus IDE session" } },
		{ { "n" }, "<leader>ab", "<cmd>ClaudeCodeAdd %<cr>", { desc = "Claude: add current buffer" } },
		{ { "v" }, "<leader>as", "<cmd>ClaudeCodeSend<cr>", { desc = "Claude: send selection" } },
		{ { "n" }, "<leader>am", "<cmd>ClaudeCodeSelectModel<cr>", { desc = "Claude: select model" } },
		{ { "n" }, "<leader>aa", "<cmd>ClaudeCodeDiffAccept<cr>", { desc = "Claude: accept diff" } },
		{ { "n" }, "<leader>ad", "<cmd>ClaudeCodeDiffDeny<cr>", { desc = "Claude: deny diff" } },
	},
}
