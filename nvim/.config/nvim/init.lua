-- Compat: this build's LuaJIT doesn't polyfill table.unpack (only the Lua
-- 5.1-style global `unpack` exists), which trips up plugins that assume
-- Lua 5.2+ (e.g. emoji.nvim). Shim it before anything else loads.
table.unpack = table.unpack or unpack

-- neorex (Neovim whose windows are Rex panes): text input in Rex's palette.
-- Lists (vim.ui.select) stay in Snacks: Rex's palette is too narrow to read
-- long rows. Only neorex reads this; plain Neovim ignores it.
vim.g.neorex_config = { ui = { input = "rex" } }

-- Neovim 0.12 experimental UI2: redesigned messages and command-line
require("vim._core.ui2").enable({})

vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.autoread = true
vim.opt.autowrite = true
vim.opt.mouse = "a"
vim.opt.complete = ".,w,b,u,o"
vim.opt.completeopt = "fuzzy,noselect,menuone,popup,nearest"
vim.opt.confirm = true
vim.opt.wildmode = "noselect:longest"
vim.opt.wildoptions = "fuzzy,pum"
vim.opt.termguicolors = true
vim.opt.cursorline = true
vim.opt.cursorlineopt = "number"
vim.opt.cmdheight = 1
vim.opt.scrolloff = 99
vim.opt.showcmd = true
vim.opt.splitright = true
vim.opt.splitbelow = true
vim.opt.shiftwidth = 4
vim.opt.tabstop = 4
vim.opt.breakindent = true
vim.opt.linebreak = true
vim.opt.ignorecase = true
vim.opt.incsearch = true
vim.opt.smartcase = true
vim.opt.smartindent = true
vim.opt.wrap = true
vim.opt.virtualedit = "block"
vim.opt.clipboard = "unnamedplus"
-- Copy via OSC52 (tunnels through tmux via allow-passthrough, no WAYLAND_DISPLAY needed).
-- Paste via system tool: OSC52 read queries don't reliably round-trip through tmux,
-- so wl-paste/pbpaste reads from the same system clipboard that OSC52 just wrote to.
-- Local macOS: skip this and let Neovim use pbcopy/pbpaste, which works in any
-- terminal (Titan's shell ignores OSC52). Over SSH, OSC52 is still needed.
local _has_osc52, _osc52 = pcall(require, "vim.ui.clipboard.osc52")
local _local_mac = vim.fn.has("mac") == 1 and not vim.env.SSH_TTY
if _has_osc52 and not _local_mac then
	local function _paste(reg)
		return function()
			if vim.fn.executable("wl-paste") == 1 then
				local flag = reg == "*" and "--primary" or "--no-newline"
				return vim.fn.systemlist("wl-paste " .. flag .. " 2>/dev/null")
			end
			return vim.fn.systemlist("pbpaste 2>/dev/null")
		end
	end
	vim.g.clipboard = {
		name = "OSC 52",
		copy = { ["+"] = _osc52.copy("+"), ["*"] = _osc52.copy("*") },
		paste = { ["+"] = _paste("+"), ["*"] = _paste("*") },
	}
end
vim.opt.textwidth = 80
vim.opt.formatoptions = "crl1"
vim.opt.pumheight = 20
vim.opt.pumborder = "rounded"
vim.opt.compatible = false
vim.opt.path = "**"
vim.opt.undofile = true
vim.opt.swapfile = false
vim.opt.backup = false
vim.opt.writebackup = false
vim.opt.diffopt:append("inline:word") -- 0.12: merge adjacent inline diff blocks
if vim.fn.has("nvim-0.13") == 1 then vim.opt.scrolloffpad = 1 end

vim.g.mapleader = ";"
vim.g.maplocalleader = ","

vim.g.loaded_matchit = 1
vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1
vim.g.loaded_remote_plugins = 1
vim.g.loaded_shada_plugin = 1
vim.g.loaded_python3_provider = 0
vim.g.loaded_2html_plugin = 1
vim.g.loaded_tutor_mode_plugin = 1
vim.g.loaded_ruby_provider = 0
vim.g.loaded_perl_provider = 0
vim.g.loaded_node_provider = 0

-- Auto-reload buffers when the underlying file is changed externally.
-- `autoread` alone is not enough: Neovim only checks the file's mtime on
-- specific events. Without this autocmd, edits made by external tools
-- (Claude Code, formatters, `git pull`, etc.) are not reflected in open
-- buffers until you manually run `:e`. CursorHold fires after `updatetime`
-- ms of inactivity, which catches the common case of staring at a buffer
-- right after an external write. The `mode() ~= "c"` guard avoids
-- triggering `:checktime` while the cmdline is open.
--
vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter", "CursorHold", "CursorHoldI", "TermLeave" }, {
	pattern = "*",
	callback = function()
		if vim.fn.mode() ~= "c" then
			vim.cmd("checktime")
		end
	end,
})

-- Surface silent reloads so it's obvious a buffer was refreshed from disk.
vim.api.nvim_create_autocmd("FileChangedShellPost", {
	pattern = "*",
	callback = function()
		vim.notify("File changed on disk. Buffer reloaded.", vim.log.levels.WARN)
	end,
})
-- end autoreload settings

-- Load Cfilter optional package
vim.cmd.packadd("cfilter")
vim.cmd.packadd("nvim.undotree")
vim.cmd.packadd("nvim.difftool")

-- snacks picker: SnacksPickerDir links to NonText, which in several schemes
-- (e.g. `default`) equals the Visual bg used for the selected row, hiding the
-- directory part of paths. Re-applied on every colorscheme change.
vim.api.nvim_create_autocmd("ColorScheme", {
	callback = function()
		local comment = vim.api.nvim_get_hl(0, { name = "Comment", link = false })
		for _, name in ipairs({ "SnacksPickerDir", "SnacksPickerPathHidden", "SnacksPickerPathIgnored" }) do
			vim.api.nvim_set_hl(0, name, { fg = comment.fg })
		end
	end,
})

-- Load persisted colorscheme or fall back to darkblue
local colorscheme_file = vim.fn.stdpath("data") .. "/colorscheme"
local f = io.open(colorscheme_file, "r")
local saved = f and f:read("*l")
if f then
	f:close()
end
pcall(vim.cmd.colorscheme, saved ~= "" and saved or "darkblue")

-- Theme sync: something outside Neovim writes the colorscheme name to this
-- file, and Neovim follows within ~500ms (fs_poll, regardless of inotify
-- quirks); FocusGained and VimEnter also catch it.
--   Linux: Omarchy's ~/.config/omarchy/hooks/theme-set hook.
--   macOS: Titan (nvim-colorscheme = true), which regenerates colors/titan.lua
--          from its theme and writes "titan" here on every theme change. The
--          name stays the same, so a change to the file reloads it even when
--          it is the scheme already in use.
local function _apply_synced_colorscheme(reload)
	local fh = io.open(colorscheme_file, "r")
	local cs = fh and vim.trim(fh:read("*l") or "")
	if fh then
		fh:close()
	end
	if cs and cs ~= "" and (reload or cs ~= vim.g.colors_name) then
		local ok, err = pcall(vim.cmd.colorscheme, cs)
		if not ok then
			vim.notify("theme sync: colorscheme '" .. cs .. "' failed: " .. tostring(err), vim.log.levels.WARN)
		end
	end
end

local _cs_poll = vim.uv.new_fs_poll()
if _cs_poll then
	_cs_poll:start(colorscheme_file, 500, function(err)
		if not err then
			vim.schedule(function()
				_apply_synced_colorscheme(true)
			end)
		end
	end)
end

vim.api.nvim_create_autocmd("FocusGained", {
	callback = function()
		_apply_synced_colorscheme(false)
	end,
})

-- Re-apply after all plugins are loaded. The early pcall above runs before
-- vim.pack.add in plugins.lua, so the colorscheme plugin isn't on the
-- runtimepath yet. VimEnter fires after startup completes and fixes that.
vim.api.nvim_create_autocmd("VimEnter", {
	once = true,
	callback = function()
		_apply_synced_colorscheme(false)
	end,
})

-- Day/night: on macOS, 'background' follows the system's appearance (checked at
-- start, on focus and every 5 s); a scheme with both modes (titan) follows. `defaults read -g AppleInterfaceStyle` prints
-- "Dark" in dark mode and fails in light mode.
if vim.fn.has("mac") == 1 then
	local function _follow_system_appearance()
		vim.system({ "defaults", "read", "-g", "AppleInterfaceStyle" }, { text = true }, function(out)
			local mode = (out.code == 0 and vim.trim(out.stdout or "") == "Dark") and "dark" or "light"
			vim.schedule(function()
				if vim.o.background ~= mode then
					vim.o.background = mode
				end
			end)
		end)
	end

	-- Setting 'background' reloads the current scheme by itself (:h 'background').
	vim.api.nvim_create_autocmd({ "VimEnter", "FocusGained" }, { callback = _follow_system_appearance })
	local _appearance_timer = vim.uv.new_timer()
	if _appearance_timer then
		_appearance_timer:start(5000, 5000, vim.schedule_wrap(_follow_system_appearance))
	end
	_follow_system_appearance()
end

-- Tell the terminal (Rex, Ghostty, ...) Neovim's folder with OSC 7, so the
-- pane title follows :cd/:tcd (and Titan opening a session) instead of
-- keeping the folder the shell reported before Neovim started.
local function _report_cwd()
	if vim.v.stderr == nil or #vim.api.nvim_list_uis() == 0 then
		return
	end
	local dir = vim.fn.getcwd():gsub("[^%w%-%._~/]", function(c)
		return ("%%%02X"):format(c:byte())
	end)
	vim.fn.chansend(vim.v.stderr, "\027]7;file://" .. vim.fn.hostname() .. dir .. "\027\\")
end
vim.api.nvim_create_autocmd({ "VimEnter", "DirChanged", "TabEnter" }, {
	callback = _report_cwd,
})

local utils = require("utils")

-- ─── Module contract ────────────────────────────────────────────────────────
-- Each module listed below is a `require()`-able Lua file that returns a
-- table describing what it contributes to the editor. The loader merges all
-- contributions and applies them once, so a module is purely declarative:
-- add an entry, comment out an entry — that's the whole feature toggle.
--
-- A module MAY return any of these keys (all optional):
--
--   options   = { [name] = value, ... }            -> vim.opt[name] = value
--   keymaps   = { { modes, lhs, rhs, opts? }, ... } -> vim.keymap.set(...)
--   unbinds   = { { modes, lhs, opts? }, ... }      -> map lhs to <Nop>
--   autocmds  = { { events, fn, opts? }, ... }      -> augroup "Config"
--   usercmds  = { { name, fn, opts? }, ... }        -> :user commands
--
-- Anything else in the returned table is ignored. A module may also have
-- top-level side effects (e.g. `plugins.lua` calling `vim.pack.add`); those
-- run at require-time, before the declarative sections are applied.
--
-- To disable a feature: comment out its line in the list below.
-- ────────────────────────────────────────────────────────────────────────────

local configurations = {}
for _, config in pairs({
	"plugins", -- third-party plugins (pack.add + setup): jump, snacks, conform, nvim-lint, nvim-autopairs, ...
	"statusline", -- custom statusline: mode, git branch, diagnostics, LSP clients, line count
	"keymaps", -- global keymaps: leader bindings, window nav, auto-pairs, Claude/Llama shortcuts
	"commands", -- :FloatingTerminal, :RunTest, :RunFile, :ColorPicker, :Keymaps, :Run
	"treesitter", -- register parsers + auto-start on FileType
	"tools/find", -- fuzzy `:find` via fd + matchfuzzy (sets 'findfunc')
	"tools/textobjects", -- custom text objects: around/inside brackets, pairs, lines
	"tools/qf", -- :Grep + quickfix window behavior (ag backend)
	"tools/languages", -- per-filetype settings: lua/go indent, eslint, cmake build, ghostty comments
	"tools/git", -- git signs in signcolumn + :Gstatus/:Gdiff/:Gblame/:Greview/:Gdiffbranch (LARGEST FILE)
	"tools/tags", -- async ctags regen on save when a project `tags` file exists
	"tools/dap", -- debug adapter (lldb via Xcode) + dap-ui — no-op if deps missing
	"tools/lsp", -- native vim.lsp via nvim-lspconfig: lua_ls, gopls, ts_ls, clangd, pyright, rust_analyzer, clojure_lsp
	"tools/ai", -- :AIChat — streams `claude -p` output into a chat split
	"tools/claude", -- claudecode.nvim keymaps (<C-l>, <leader>af/ab/as/am/aa/ad)
}) do
	package.loaded[config] = false
	local config_setup = require(config)
	if type(config_setup) == "table" then
		for key, value in pairs(config_setup) do
			configurations[key] = utils.merge_table(configurations[key], value)
		end
	end
end

local function check_keymap(modes, lhs, rhs)
	assert(type(modes) == "table", "invalid 'modes' type")
	for _, mode in pairs(modes) do
		local previous = vim.fn.maparg(lhs, mode)
		assert(
			string.len(previous) == 0,
			string.format("multiple declaration of keymap '%s' in mode %s: '%s' & '%s'", lhs, mode, rhs, previous)
		)
	end
end

-- Clear all mappings that would have been created by plugins and set our owns
vim.cmd.mapclear()
-- Restore built-in comment mappings (gc/gcc) cleared by mapclear
vim.keymap.set({ "n", "x" }, "gc", function()
	return require("vim._comment").operator()
end, { expr = true, desc = "Toggle comment" })
vim.keymap.set("n", "gcc", function()
	return require("vim._comment").operator() .. "_"
end, { expr = true, desc = "Toggle comment line" })
vim.keymap.set("o", "gc", function()
	require("vim._comment").textobject()
end, { desc = "Comment textobject" })
-- Restore built-in incremental treesitter selection cleared by mapclear
vim.keymap.set({ "x" }, "[n", function()
	require("vim.treesitter._select").select_prev(vim.v.count1)
end, { desc = "Select previous node" })
vim.keymap.set({ "x" }, "]n", function()
	require("vim.treesitter._select").select_next(vim.v.count1)
end, { desc = "Select next node" })
vim.keymap.set({ "x", "o" }, "an", function()
	if vim.treesitter.get_parser(nil, nil, { error = false }) then
		require("vim.treesitter._select").select_parent(vim.v.count1)
	end
end, { desc = "Select parent (outer) node" })
vim.keymap.set({ "x", "o" }, "in", function()
	if vim.treesitter.get_parser(nil, nil, { error = false }) then
		require("vim.treesitter._select").select_child(vim.v.count1)
	end
end, { desc = "Select child (inner) node" })
local explicit_lhs = {}
for _, keymap in pairs(configurations.keymaps or {}) do
	for _, m in pairs(keymap[1]) do
		explicit_lhs[m .. keymap[2]] = true
	end
end

for _, keymap in pairs(configurations.keymaps or {}) do
	local mode, lhs, rhs, opts = unpack(keymap)

	check_keymap(mode, lhs, rhs)
	vim.keymap.set(mode, lhs, rhs, opts)
	if type(rhs) ~= "function" then
		local left, right = string.find(rhs, "<[ACS]%-%a>")
		local len = string.len(rhs)
		if len == 1 or (left == 1 and right == len) then
			local skip = false
			for _, m in pairs(mode) do
				if explicit_lhs[m .. rhs] then
					skip = true
					break
				end
			end
			if not skip then
				vim.keymap.set(mode, rhs, "<Nop>")
			end
		end
	end
end

-- Unset unwanted default bindings
for _, unbind in pairs(configurations.unbinds or {}) do
	local mode, lhs, opts = unpack(unbind)
	vim.keymap.set(mode, lhs, "<Nop>", opts)
end

-- Load autocommands
vim.api.nvim_create_augroup("Config", { clear = true })
for _, au in pairs(configurations.autocmds or {}) do
	local events, fn, opts = unpack(au)
	vim.api.nvim_create_autocmd(
		events,
		vim.tbl_extend("error", {
			group = "Config",
			callback = fn,
		}, opts or {})
	)
end

-- Load custom user commands
for _, user in pairs(configurations.usercmds or {}) do
	local name, callback, opts = unpack(user)
	vim.api.nvim_create_user_command(name, callback, opts or {})
end

-- Load options
for name, value in pairs(configurations.options or {}) do
	vim.opt[name] = value
end
