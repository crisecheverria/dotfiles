-- Third-party plugin installation (vim.pack.add) + per-plugin setup().
-- Contributes: nothing through the module contract — everything runs as
-- side effects at require-time. This file owns: jump, nvim-dap, snacks.nvim,
-- nvim-autopairs, conform.nvim, nvim-lint, and `present.nvim` (self-authored).
-- Disable: comment out individual `vim.pack.add(...)` blocks below.

-- Installing this plugin because I coded myself, so it doenst count as
-- a plugin:
vim.pack.add({ "https://github.com/crisecheverria/present.nvim" })
require("present").setup({
	-- footer_image = {
	-- 	path = "~/zk-notes/assets/terminal-contraataca.png",
	-- 	width = 140,
	-- 	height = 24,
	-- },
})

-- image.nvim: renders images (e.g. in present.nvim slides) via the terminal's
-- graphics protocol. Needs a Kitty-protocol-capable terminal; works in tmux
-- with `allow-passthrough on` (tmux 3.3+).
vim.pack.add({ "https://github.com/3rd/image.nvim" })
require("image").setup()

-- A jump plugin
vim.pack.add({ "https://github.com/yorickpeterse/nvim-jump" })
require("jump").setup({
	labels = "abcdef",
})

-- nvim-dap (used by tools/dap.lua for lldb-based C/C++/ObjC debugging)
vim.pack.add({ "https://github.com/mfussenegger/nvim-dap" })

-- guh.nvim: minimal GitHub integration (PRs, issues, diffs, CI logs via `gh` CLI)
vim.pack.add({ "https://github.com/justinmk/guh.nvim" })

-- nvim-lspconfig: ships per-server configs as lsp/<server>.lua files that the
-- 0.11+ native LSP picks up via vim.lsp.config / vim.lsp.enable. Servers are
-- enabled in lua/tools/lsp.lua.
vim.pack.add({ "https://github.com/neovim/nvim-lspconfig" })

-- ziglang/zig.vim: Zig syntax highlighting, filetype detection, and integrations.
vim.g.zig_fmt_autosave = 0 -- disable format-on-save from zig.vim, conform handles it
vim.pack.add({ "https://codeberg.org/ziglang/zig.vim" })

-- nvim-treesitter: parser installer only (highlighting handled by treesitter.lua)
vim.pack.add({ "https://github.com/nvim-treesitter/nvim-treesitter" })

-- snacks.nvim: floating terminal (used by claudecode), global picker (files,
-- grep, buffers, explorer — see lua/keymaps.lua), and startup dashboard with a
-- small keys menu.
--
-- The picker replaced fzf-lua here: its matcher is pure Lua, so live grep no
-- longer shells out per keystroke to decorate results (fzf-lua's multiprocess
-- grep spawned a headless nvim per keystroke for icons, and overlapping spawns
-- silently dropped reload output — typed query visible, results list empty).
vim.pack.add({ "https://github.com/folke/snacks.nvim" })
require("snacks").setup({
	picker = {
		enabled = true,
		-- Fullscreen with the preview stacked underneath, mirroring the old
		-- fzf-lua `winopts` (fullscreen + vertical down:50%).
		--
		-- Registered as a named preset rather than an inline `layout.layout`
		-- box: snacks skips preset resolution entirely once a box is present,
		-- so an inline box would also drag `vim.ui.select` (:Emoji,
		-- :ColorPicker) and the explorer sidebar into fullscreen.
		layouts = {
			fullscreen = {
				fullscreen = true,
				layout = {
					backdrop = false,
					box = "vertical",
					border = "rounded",
					title = "{title} {live} {flags}",
					title_pos = "center",
					{ win = "input", height = 1, border = "bottom" },
					{ win = "list", border = "none" },
					{ win = "preview", title = "{preview}", height = 0.5, border = "top" },
				},
			},
		},
		layout = { cycle = true, preset = "fullscreen" },
		win = {
			input = {
				keys = {
					-- Shift-Up/Down page the result list (not the preview).
					["<CR>"] = { "tab", mode = { "i", "n" } }, -- open selection in a new tab
					["<S-Down>"] = { "list_scroll_down", mode = { "i", "n" } },
					["<S-Up>"] = { "list_scroll_up", mode = { "i", "n" } },
					["<Home>"] = { "list_top", mode = { "i", "n" } },
					["<End>"] = { "list_bottom", mode = { "i", "n" } },
					-- Send every result to the quickfix list, not just the
					-- selection (fzf-lua's `select-all+accept`).
					["<c-q>"] = { "qflist_all", mode = { "i", "n" } },
				},
			},
			list = {
				keys = {
					["<CR>"] = "tab",
					["<S-Down>"] = "list_scroll_down",
					["<S-Up>"] = "list_scroll_up",
					["<Home>"] = "list_top",
					["<End>"] = "list_bottom",
					["<c-q>"] = "qflist_all",
				},
			},
		},
		sources = {
			explorer = { hidden = true }, -- show dotfiles in the tree
		},
	},
	explorer = { enabled = true, replace_netrw = false },
	notifier = {
		enabled = true,
		timeout = 4000,
		style = "compact",
		top_down = true,
	},
	dashboard = {
		enabled = true,
		preset = {
			keys = {
				{
					icon = " ",
					key = "f",
					desc = "Find file",
					action = function()
						Snacks.picker.files()
					end,
				},
				{
					icon = " ",
					key = "g",
					desc = "Live grep",
					action = function()
						Snacks.picker.grep()
					end,
				},
				{ icon = " ", key = "r", desc = "Recent files", action = ":lua Snacks.dashboard.pick('oldfiles')" },
				{
					icon = " ",
					key = "c",
					desc = "Config",
					action = ":edit " .. vim.fn.stdpath("config") .. "/init.lua",
				},
				{ icon = " ", key = "q", desc = "Quit", action = ":qa" },
			},
		},
		sections = {
			{ section = "header" },
			{ section = "keys", gap = 1, padding = 1 },
		},
	},
})

-- claudecode.nvim: the real Claude Code WebSocket/MCP protocol (same one the
-- official VS Code/JetBrains extensions use), so this session sees open
-- buffers, selections and diagnostics, and understands @-mentions of files
-- already open in Neovim. Rendered as a floating panel docked to the right
-- half via snacks.nvim's terminal provider. Keymaps live in tools/claude.lua.
vim.pack.add({ "https://github.com/coder/claudecode.nvim" })
require("claudecode").setup({
	git_repo_cwd = true,
	terminal = {
		provider = "snacks",
		-- claudecode.nvim's diff-review cleanup restores the terminal's width
		-- from THIS key, not from snacks_win_opts.width, even on the "snacks"
		-- provider -- without it, closing a diff tab shrinks the terminal to
		-- its own hardcoded default (0.30) regardless of what snacks_win_opts
		-- says. Keep this equal to snacks_win_opts.width below.
		split_width_percentage = 0.5,
		snacks_win_opts = {
			position = "right",
			width = 0.5,
			border = "rounded",
			-- <C-l> in tools/claude.lua is a normal-mode keymap, so it doesn't
			-- fire while focus is inside the terminal (those keystrokes go
			-- straight to the pty). This is the terminal-mode counterpart,
			-- scoped to this window only: hides without killing the session.
			keys = {
				claude_hide = {
					"<C-l>",
					function(self)
						self:hide()
					end,
					mode = "t",
					desc = "Hide Claude",
				},
				-- Move focus back to the previous window without touching the
				-- Claude window itself -- it stays open and visible (still
				-- streaming output), unlike <C-l>/hide() which closes it.
				claude_blur = {
					"<C-z>",
					function()
						vim.cmd("wincmd p")
					end,
					mode = { "n", "t" },
					desc = "Blur Claude (keep visible)",
				},
			},
		},
	},
	-- A proposed diff otherwise splits whatever window layout you're already
	-- in. Opening it in its own tab keeps the working layout untouched --
	-- :w/<leader>aa to accept, :q/<leader>ad to reject, then switch back.
	diff_opts = {
		open_in_new_tab = true,
		hide_terminal_in_new_tab = true,
	},
})

-- servery.nvim: switch between whole Neovim sessions, one per project,
-- using Nvim's native `:connect`/`:detach` (client-server, not a
-- multiplexer) -- each session is a detached headless `nvim --listen`
-- process that outlives the terminal unless you kill it, so it replaces
-- what tmux was doing at the "which project am I in" level. Since every
-- spawned instance loads this same config, switching to a project also
-- gets you its own claudecode.nvim IDE session for free. Bound to <C-f> in
-- keymaps.lua.
vim.pack.add({ "https://github.com/wurli/servery.nvim" })
require("servery").setup({
	dirs = function()
		local out = { vim.fn.expand("~/dotfiles") }
		for _, root in ipairs({ "~/projects", "~/personal" }) do
			root = vim.fn.expand(root)
			for name, kind in vim.fs.dir(root) do
				if kind == "directory" then
					table.insert(out, vim.fs.joinpath(root, name))
				end
			end
		end
		return out
	end,
	ui = { provider = "snacks" },
})

-- nvim-autopairs: insert/skip pairs, <BS> deletes both halves, <CR> expands
-- {|} into a multi-line block. Treesitter-aware (no autopair inside strings/
-- comments where it would be wrong, e.g. apostrophe in "don't").
vim.pack.add({ "https://github.com/windwp/nvim-autopairs" })
require("nvim-autopairs").setup({
	check_ts = true,
	fast_wrap = {},
})

-- LuaSnip: snippet engine (expand/jump keymaps in lua/keymaps.lua). Custom
-- snippets live in lua/luasnip/*.lua and are lazy-loaded per filetype.
-- jsregexp is an optional C extension used for regex-based transforms in
-- snippets; auto-built in the background on first launch if the compiled
-- artifact is missing (requires `make` + a C compiler).
vim.pack.add({ "https://github.com/L3MON4D3/LuaSnip" })

local function ensure_jsregexp_built()
	local luasnip_lua_path = vim.api.nvim_get_runtime_file("lua/luasnip/init.lua", false)[1]
	if not luasnip_lua_path then
		return
	end

	local luasnip_root = vim.fn.fnamemodify(luasnip_lua_path, ":h:h:h")
	local artifact = luasnip_root .. "/deps/jsregexp/jsregexp.so"
	if vim.fn.has("win32") == 1 then
		artifact = luasnip_root .. "/deps/jsregexp/jsregexp.dll"
	end

	if not vim.uv.fs_stat(artifact) then
		vim.notify("Building LuaSnip jsregexp in the background...", vim.log.levels.INFO)
		vim.system({ "make", "install_jsregexp" }, { cwd = luasnip_root }, function(out)
			vim.schedule(function()
				if out.code == 0 then
					vim.notify("LuaSnip jsregexp built successfully!", vim.log.levels.INFO)
				else
					vim.notify(
						"Failed to build LuaSnip jsregexp:\n" .. (out.stderr or out.stdout or ""),
						vim.log.levels.ERROR
					)
				end
			end)
		end)
	end
end
ensure_jsregexp_built()

local snippet_path = vim.fn.stdpath("config") .. "/lua/luasnip/"
if vim.uv.fs_stat(snippet_path) then
	require("luasnip.loaders.from_lua").lazy_load({ paths = { snippet_path } })
end

require("luasnip").setup({
	update_events = { "TextChanged", "TextChangedI" },
	enable_autosnippets = true,
	store_selection_keys = "<Tab>",
})

-- emoji.nvim: `:Emoji` picker (bound to <leader>ie) to insert emojis/kaomojis
-- at the cursor via vim.ui.select. plugin_path is overridden because it
-- defaults to a lazy.nvim-style path; vim.pack installs under site/pack/core.
vim.pack.add({ "https://github.com/Allaman/emoji.nvim" })
require("emoji").setup({
	plugin_path = vim.fs.joinpath(vim.fn.stdpath("data"), "site/pack/core/opt/"),
})

-- code-preview.nvim: shows a diff preview in Neovim before Claude Code (or
-- other supported agents) writes a file change, via PreToolUse/PostToolUse
-- hooks. Per-project opt-in: run `:CodePreviewInstallClaudeCodeHooks` inside
-- a project to write the hooks to its .claude/settings.local.json.
vim.pack.add({ "https://github.com/Cannon07/code-preview.nvim" })
require("code-preview").setup()

-- render-markdown.nvim: in-buffer markdown rendering (headings, code fences,
-- bold/italic conceal, etc). Also used by the AI chat buffer in
-- lua/tools/ai.lua, which sets conceallevel=2 window-locally.
vim.pack.add({ "https://github.com/MeanderingProgrammer/render-markdown.nvim" })
require("render-markdown").setup({})
vim.api.nvim_create_autocmd("FileType", {
	pattern = "markdown",
	callback = function(ev)
		vim.keymap.set("n", "<leader>m", "<cmd>RenderMarkdown buf_toggle<cr>", {
			buffer = ev.buf,
			desc = "Toggle markdown rendering",
		})
	end,
})

-- conform.nvim: formatters per filetype, format on save. Filetypes without a
-- declared formatter are skipped — no LSP fallback (conform's default is to
-- not call vim.lsp.buf.format() unless told to).
vim.pack.add({ "https://github.com/stevearc/conform.nvim" })
require("conform").setup({
	formatters = {
		["clang-format"] = {
			command = vim.fn.executable("/opt/homebrew/opt/llvm/bin/clang-format") == 1
					and "/opt/homebrew/opt/llvm/bin/clang-format"
				or "clang-format",
		},
		-- eslint_d errors out (and crashes JSON parsing) when a project has no
		-- eslint config. Only run it when one is found upward from the file.
		eslint_d = {
			condition = function(_, ctx)
				return vim.fs.find({
					".eslintrc",
					".eslintrc.json",
					".eslintrc.js",
					".eslintrc.cjs",
					".eslintrc.yaml",
					".eslintrc.yml",
					"eslint.config.js",
					"eslint.config.mjs",
					"eslint.config.cjs",
					"eslint.config.ts",
				}, { upward = true, path = ctx.dirname })[1] ~= nil
			end,
		},
	},
	formatters_by_ft = {
		lua = { "stylua" },
		go = { "goimports", "gofmt" },
		javascript = { "eslint_d", "prettier" },
		typescript = { "eslint_d", "prettier" },
		javascriptreact = { "eslint_d", "prettier" },
		typescriptreact = { "eslint_d", "prettier" },
		c = { "clang-format" },
		cpp = { "clang-format" },
		rust = { "rustfmt" },
		toml = { "taplo" },
		zig = { "zigfmt" },
	},
	format_on_save = { timeout_ms = 5000 },
})

-- nvim-lint: async linters per filetype. Selene runs on Lua buffers; the
-- autocmd kicks off `try_lint` after writes/insert-leaves and on buffer load.
vim.pack.add({ "https://github.com/mfussenegger/nvim-lint" })
require("lint").linters_by_ft = {
	lua = { "selene" },
	javascript = { "oxlint" },
	javascriptreact = { "oxlint" },
	typescript = { "oxlint" },
	typescriptreact = { "oxlint" },
	-- cpp/clojure intentionally absent: clangd's --clang-tidy,
	-- and clojure-lsp's embedded clj-kondo already provide those diagnostics via LSP.
}

-- Prefer the project-local oxlint binary when present, fall back to PATH.
if require("lint").linters.oxlint then
	require("lint").linters.oxlint.cmd = function()
		local local_bin = vim.fs.find("node_modules/.bin/oxlint", {
			upward = true,
			path = vim.fn.expand("%:p:h"),
		})[1]
		return local_bin or "oxlint"
	end
end

-- Selene reads stdin, so it can't infer the file's location and falls back to
-- nvim's cwd when walking up for selene.toml. Anchor it to the buffer's dir
-- so nvim/selene.toml (and its `vim` std) is found regardless of where nvim
-- was launched.
if require("lint").linters.selene then
	require("lint").linters.selene.cwd = function()
		return vim.fn.expand("%:p:h")
	end
end
vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost", "InsertLeave" }, {
	callback = function()
		require("lint").try_lint(nil, {
			filter = function(linter)
				local cmd = type(linter.cmd) == "function" and linter.cmd() or linter.cmd
				return vim.fn.executable(cmd) == 1
			end,
		})
	end,
})

-- Omarchy theme plugins. Installed so that theme switching via the
-- ~/.config/omarchy/hooks/theme-set hook works with this config.
-- Omarchy is Linux-only, so skip on macOS.
if vim.uv.os_uname().sysname == "Linux" then
	vim.pack.add({ "https://github.com/catppuccin/nvim" }) -- catppuccin, catppuccin-latte
	vim.pack.add({ "https://github.com/bjarneo/ethereal.nvim" }) -- ethereal
	vim.pack.add({ "https://github.com/neanias/everforest-nvim" }) -- everforest
	vim.pack.add({ "https://github.com/kepano/flexoki-neovim" }) -- flexoki-light
	vim.pack.add({ "https://github.com/ellisonleao/gruvbox.nvim" }) -- gruvbox
	vim.pack.add({ "https://github.com/bjarneo/aether.nvim" }) -- hackerman dependency
	vim.pack.add({ "https://github.com/bjarneo/hackerman.nvim" }) -- hackerman
	vim.pack.add({ "https://github.com/rebelot/kanagawa.nvim" }) -- kanagawa
	vim.pack.add({ "https://github.com/omacom-io/lumon.nvim" }) -- lumon
	vim.pack.add({ "https://github.com/tahayvr/matteblack.nvim" }) -- matte-black
	vim.pack.add({ "https://github.com/OldJobobo/miasma.nvim" }) -- miasma
	vim.pack.add({ "https://github.com/EdenEast/nightfox.nvim" }) -- nord (nordfox colorscheme)
	vim.pack.add({ "https://github.com/ribru17/bamboo.nvim" }) -- osaka-jade (bamboo colorscheme)
	vim.pack.add({ "https://github.com/OldJobobo/retro-82.nvim" }) -- retro-82
	vim.pack.add({ "https://github.com/rose-pine/neovim" }) -- rose-pine (rose-pine-dawn colorscheme)
	vim.pack.add({ "https://github.com/folke/tokyonight.nvim" }) -- tokyo-night (tokyonight-night colorscheme)
	vim.pack.add({ "https://github.com/bjarneo/vantablack.nvim" }) -- vantablack
	vim.pack.add({ "https://github.com/bjarneo/white.nvim" }) -- white
end

-- oil.nvim: a directory is a buffer you edit. Rename by editing a line, `dd`
-- to delete, cut and paste to move, then `:w` to apply. Takes over `nvim .`
-- and `:e dir/` (netrw is off), and `-` opens the current file's folder (`-`
-- again goes up; the key is in keymaps.lua, as init.lua clears plugins' own).
-- Snacks' explorer stays on <leader>e for the tree.
vim.pack.add({ "https://github.com/stevearc/oil.nvim" })
require("oil").setup({
	default_file_explorer = true,
	view_options = { show_hidden = true }, -- dotfiles, as the Snacks tree shows them
	skip_confirm_for_simple_edits = true, -- renames and new files apply on :w without asking
	watch_for_changes = true, -- files Claude makes in Titan show up without :e
})

-- titan.nvim: Titan's sessions in Neovim. The plugin starts titand the first
-- time it's needed. Switching between the two: stop titand first
-- (`pkill -x titand`), else the plugin finds the one running and uses it.
-- true: the published plugin from GitHub, which builds its own titand
--   (`cargo build --release`, a few minutes the first time; after an
--   update, :Titan build, then :Titan restart).
-- false: the titan-gpui repo, added to the runtimepath; after rebuilding
--   titand, stop it and the next :Titan starts the new build.
local titan_published = false

if titan_published then
	vim.api.nvim_create_autocmd("PackChanged", {
		callback = function(ev)
			if ev.data.spec.name == "titan.nvim" and ev.data.kind ~= "delete" then
				vim.system({ "cargo", "build", "--release" }, { cwd = ev.data.path })
			end
		end,
	})
	vim.pack.add({ "https://github.com/crisecheverria/titan.nvim" })
	require("titan").setup()
else
	local titan_repo = vim.fn.expand("~/personal/titan-gpui")
	if vim.uv.fs_stat(titan_repo .. "/apps/titan-nvim") then
		vim.opt.rtp:append(titan_repo .. "/apps/titan-nvim")
		require("titan").setup({
			cmd = { titan_repo .. "/target/debug/titand" },
			markdown = "titan", -- feeds in titan.nvim's own style; render-markdown keeps other Markdown
			factory = true, -- Spaces' sessions run as factory sessions; :Titan board shows its board and S to ship
			-- mddog built from ~/personal/mddog until its next release: : and i in
			-- the session's mddog pane go back to Neovim. Remove after the release.
			reader = vim.fn.expand("~/personal/mddog/target/release/mdd"),
		})
	end
end

-- md-render.nvim, only in Kitty (not in Rex/neorex): Markdown preview with
-- headings drawn bigger through Kitty's text sizing protocol (OSC 66).
-- Titan's session panes show their conversation in it by default
-- (lua/tools/titan_md.lua).
--   ;mp  preview in place of the source (toggle); in a Titan pane, preview ↔ feed
--   ;mt  preview in a new tab
--   :MdRender pager   full-screen reader         :MdRender textsize on|off|toggle
-- Keys go through the module contract: init.lua runs mapclear after modules load.
local keymaps = {}
if vim.env.KITTY_WINDOW_ID and not vim.env.REX_BLOCK then
	vim.pack.add({ "https://github.com/delphinus/md-render.nvim" })
	local titan_md = require("tools.titan_md")
	-- With the line_fontsize build (Kitty PATH), Neovim draws the big headings
	-- itself: in Titan's feed, Markdown files and md-render (lua/tools/fontsize.lua).
	-- The feed then stays in the pane; ;mp still opens md-render (pictures).
	local fontsize = require("tools.fontsize")
	titan_md.setup({ auto = not fontsize.supported() })
	fontsize.setup()
	-- Pictures in Titan's feed, with Neovim's vim.ui.img (lua/tools/titan_img.lua).
	require("tools.titan_img").setup()
	keymaps = {
		{ { "n" }, "<leader>mp", titan_md.toggle, { desc = "Markdown preview (toggle); in a Titan pane, preview or feed" } },
		{ { "n" }, "<leader>mt", "<cmd>MdRender tab<cr>", { desc = "Markdown preview in tab (toggle)" } },
	}
end

return { keymaps = keymaps }
