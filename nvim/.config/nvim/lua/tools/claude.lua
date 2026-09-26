-- Native Neovim replacement for the tmux-based Claude workflow
-- (tmux/.config/tmux/plugins/tmux-claude-session-manager, aka tmux-claude-hatch):
-- several `claude` CLIs running as background terminal buffers, one per
-- task/project, surfaced in a floating panel and a status/preview picker --
-- without needing tmux just to keep more than one session around.
--
-- Two halves:
--
-- 1. claudecode.nvim (setup in plugins.lua) runs the real Claude Code
--    WebSocket/MCP protocol server for this Neovim instance -- the same one
--    the official VS Code/JetBrains extensions speak. Its own dedicated
--    terminal (<leader>ac/af/ab/as/am/aa/ad below) is the one with the
--    convenience commands: :ClaudeCodeAdd, send-selection, diff review.
-- 2. This module manages any number of *additional* `claude` sessions --
--    each its own terminal buffer/process, for independent background
--    tasks. Every one of them is also handed CLAUDE_CODE_SSE_PORT +
--    ENABLE_IDE_INTEGRATION for claudecode.nvim's already-running server
--    (see ide_env() below), so they see the same open-buffers/selection
--    state too -- the server broadcasts to every connected client, not just
--    the one claudecode.nvim itself opened. Status per session
--    (working/waiting/idle) comes from `claude agents --json` (Claude Code
--    >= 2.1.139), matched by pid -- the same mechanism the tmux plugin
--    used, so no Claude Code hooks are required.
--
-- `<leader>al` lists both kinds together (plus any `claude` running loose
-- outside Neovim), with a live terminal preview; `/compact`, `/clear`,
-- `/model`, `/mcp`, `/context` and `@file` all work unmodified inside every
-- session because each one is the real interactive `claude` TUI in a real
-- pty -- its own input box is the "chat" box, nothing here reimplements it.
--
-- Contributes: keymaps, usercmds.

local M = {}

M.sessions = {} -- background sessions this Neovim instance started
M.panel = { win = nil }
M.current = nil

local function git_root(path)
	local result = vim.system({ "git", "-C", path, "rev-parse", "--show-toplevel" }, { text = true }):wait()
	if result.code == 0 then
		return vim.trim(result.stdout)
	end
	return nil
end

-- Mirrors claudecode.nvim's own cwd resolution (build_config in
-- claudecode/terminal.lua): git root of the *current buffer's file*, not
-- Neovim's global cwd. Those two diverge as soon as you open a file from a
-- different project than the one Neovim happened to be launched in -- and a
-- background session spawned at the wrong directory is exactly the case
-- that silently fails to join the IDE server (see ide_env() above).
local function default_cwd()
	local file = vim.fn.expand("%:p")
	local base = (file ~= "" and vim.fn.fnamemodify(file, ":h")) or vim.fn.getcwd()
	return git_root(base) or base
end

-- Env vars that let a plain `claude` process join claudecode.nvim's
-- already-running WebSocket server for this Neovim instance, the same way
-- its own managed terminal does (see claudecode/terminal.lua's
-- get_claude_command_and_env). The server broadcasts open-buffer/selection
-- state to every connected client, so this is enough for a background
-- session to get the same awareness -- no separate server per session.
-- Returns nil (no extra env) if claudecode.nvim isn't loaded or its server
-- hasn't started.
--
-- Verified (headless, by inspecting the spawned process's open sockets):
-- the `claude` process only actually opens the local connection when its
-- own cwd relates to the workspace the server was started for -- an
-- unrelated cwd (e.g. a directory outside this project) gets these env vars
-- but silently stays a plain session. spawn_session()'s default cwd (the
-- git root) already satisfies this for the common case; a session opened
-- for a different project deliberately won't get buffer awareness for
-- *this* project's buffers.
local function ide_env()
	local ok, server = pcall(require, "claudecode.server.init")
	if not ok or type(server.state) ~= "table" or not server.state.port then
		return nil
	end
	return {
		ENABLE_IDE_INTEGRATION = "true",
		CLAUDE_CODE_SSE_PORT = tostring(server.state.port),
		-- Not proven necessary on its own, but claudecode.nvim sets this on its
		-- own managed terminal alongside the two above, so it's included here
		-- for parity at no real cost.
		FORCE_CODE_TERMINAL = "true",
	}
end

-- Status: `claude agents --json` lists every running session (interactive
-- and background) system-wide, keyed by pid -- regardless of whether it was
-- started by this Neovim instance, another terminal, or tmux.
local agents_by_pid = {}

local function refresh_agents()
	agents_by_pid = {}
	local ok, result = pcall(function()
		return vim.system({ "claude", "agents", "--json" }, { text = true }):wait(500)
	end)
	if not ok or not result or result.code ~= 0 or not result.stdout or result.stdout == "" then
		return
	end
	local ok_json, agents = pcall(vim.json.decode, result.stdout)
	if not ok_json or type(agents) ~= "table" then
		return
	end
	for _, agent in ipairs(agents) do
		if agent.pid then
			agents_by_pid[agent.pid] = agent
		end
	end
end

local STATUS = {
	busy = { "● working", "DiagnosticError" },
	waiting = { "● waiting", "DiagnosticWarn" },
	idle = { "● idle", "DiagnosticOk" },
}

-- describe(pid, fallback_running) -> icon, hl, name
local function describe(pid, fallback_running)
	local agent = pid and agents_by_pid[pid]
	if agent then
		local status = STATUS[agent.status] or { "● " .. tostring(agent.status), "Comment" }
		return status[1], status[2], agent.name
	end
	if fallback_running then
		return "● running", "Comment", nil
	end
	return "○ exited", "Comment", nil
end

local function remove_session(session)
	for i, s in ipairs(M.sessions) do
		if s == session then
			table.remove(M.sessions, i)
			break
		end
	end
	if M.current == session then
		M.current = M.sessions[1]
		if M.current then
			M.show_session(M.current)
		elseif M.panel.win and vim.api.nvim_win_is_valid(M.panel.win) then
			vim.api.nvim_win_close(M.panel.win, true)
			M.panel.win = nil
		end
	end
end

--- Start a new background `claude` session rooted at `cwd` (defaults to the
--- current project's git root). Returns the session table, or nil on failure.
function M.spawn_session(cwd)
	cwd = (cwd and cwd ~= "") and cwd or default_cwd()
	if vim.fn.isdirectory(cwd) == 0 then
		vim.notify("claude: not a directory: " .. cwd, vim.log.levels.ERROR)
		return nil
	end

	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "hide"

	local session = {
		buf = buf,
		cwd = cwd,
		name = vim.fn.fnamemodify(cwd, ":t"),
		created = os.time(),
	}

	local job_id = vim.api.nvim_buf_call(buf, function()
		return vim.fn.jobstart({ "claude" }, {
			cwd = cwd,
			term = true,
			env = ide_env(),
			on_exit = function()
				vim.schedule(function()
					remove_session(session)
				end)
			end,
		})
	end)

	if job_id <= 0 then
		vim.api.nvim_buf_delete(buf, { force = true })
		vim.notify("claude: failed to start `claude` in " .. cwd, vim.log.levels.ERROR)
		return nil
	end

	session.job_id = job_id
	session.pid = vim.fn.jobpid(job_id)
	table.insert(M.sessions, session)
	return session
end

local function panel_geometry()
	local width = math.floor(vim.o.columns * 0.5)
	return {
		relative = "editor",
		width = width,
		height = vim.o.lines - vim.o.cmdheight - 3,
		row = 1,
		col = vim.o.columns - width - 1,
		style = "minimal",
		border = "rounded",
	}
end

--- Show `session` in the floating right-half panel, opening it if needed.
function M.show_session(session)
	M.current = session
	if M.panel.win and vim.api.nvim_win_is_valid(M.panel.win) then
		vim.api.nvim_win_set_buf(M.panel.win, session.buf)
		vim.api.nvim_set_current_win(M.panel.win)
	else
		M.panel.win = vim.api.nvim_open_win(session.buf, true, panel_geometry())
		vim.wo[M.panel.win].winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder"
	end
	vim.cmd("startinsert")
end

--- Toggle the panel: hide it if open, otherwise show the last-viewed session
--- (or the first running one).
function M.toggle_panel()
	if M.panel.win and vim.api.nvim_win_is_valid(M.panel.win) then
		vim.api.nvim_win_close(M.panel.win, false)
		M.panel.win = nil
		return
	end
	M.current = M.current or M.sessions[1]
	if not M.current then
		vim.notify("claude: no background sessions -- :ClaudeSessionNew to start one", vim.log.levels.INFO)
		return
	end
	M.show_session(M.current)
end

--- Prompt for a directory and start+show a new background session there.
function M.new_session()
	local dir = vim.fn.input("Claude session directory: ", default_cwd(), "dir")
	if dir == "" then
		return
	end
	local session = M.spawn_session(vim.fn.expand(dir))
	if session then
		M.show_session(session)
	end
end

--- Stop the session currently shown in the panel.
function M.kill_current()
	if not M.current then
		vim.notify("claude: no current session", vim.log.levels.INFO)
		return
	end
	vim.fn.jobstop(M.current.job_id)
end

--- Jump to an external session's project: there's no process of ours to
--- attach to, so this just gets Neovim there -- switch to an already-open
--- buffer under that directory if one exists, otherwise open a file
--- explorer rooted at it.
function M.goto_external(item)
	local cwd = item.cwd
	if not cwd or cwd == "" then
		vim.notify("claude: no directory known for '" .. tostring(item.name) .. "'", vim.log.levels.WARN)
		return
	end

	-- Resolved through fs_realpath (not just fnamemodify ":p"), since a
	-- symlinked path (e.g. macOS's /tmp) would otherwise never prefix-match a
	-- buffer name that Neovim already resolved when the file was opened.
	local root = (vim.uv.fs_realpath(cwd) or vim.fn.fnamemodify(cwd, ":p")) .. "/"
	local target_buf = nil
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buflisted then
			local name = vim.api.nvim_buf_get_name(buf)
			if name ~= "" then
				local real = vim.uv.fs_realpath(name) or vim.fn.fnamemodify(name, ":p")
				if vim.startswith(real, root) then
					target_buf = buf
					break
				end
			end
		end
	end

	vim.cmd("cd " .. vim.fn.fnameescape(cwd))
	if target_buf then
		vim.api.nvim_set_current_buf(target_buf)
	else
		Snacks.explorer({ cwd = cwd })
	end
	vim.notify(
		"claude: '" .. tostring(item.name) .. "' runs externally -- switched Neovim to " .. cwd,
		vim.log.levels.INFO
	)
end

-- Picker ----------------------------------------------------------------

local function ide_item()
	local ok, terminal = pcall(require, "claudecode.terminal")
	if not ok then
		return nil
	end
	local buf = terminal.get_active_terminal_bufnr()
	if not buf or not vim.api.nvim_buf_is_valid(buf) then
		return nil
	end
	local job_id = vim.b[buf].terminal_job_id
	local pid = job_id and vim.fn.jobpid(job_id) or nil
	local icon, hl, name = describe(pid, true)
	name = name or "Claude Code (IDE session)"
	return {
		text = "ide " .. name,
		buf = buf,
		kind = "ide",
		icon = icon,
		icon_hl = hl,
		name = name,
		cwd = vim.fn.getcwd(),
	}
end

local function background_items()
	local items = {}
	for _, session in ipairs(M.sessions) do
		local icon, hl, name = describe(session.pid, true)
		items[#items + 1] = {
			text = (name or session.name) .. " " .. session.cwd,
			buf = session.buf,
			session = session,
			kind = "background",
			icon = icon,
			icon_hl = hl,
			name = name or session.name,
			cwd = session.cwd,
		}
	end
	return items
end

local function external_items()
	local tracked = {}
	for _, session in ipairs(M.sessions) do
		if session.pid then
			tracked[session.pid] = true
		end
	end
	local ok, terminal = pcall(require, "claudecode.terminal")
	if ok then
		local buf = terminal.get_active_terminal_bufnr()
		local job_id = buf and vim.b[buf].terminal_job_id
		local pid = job_id and vim.fn.jobpid(job_id)
		if pid then
			tracked[pid] = true
		end
	end

	local items = {}
	for pid, agent in pairs(agents_by_pid) do
		if not tracked[pid] and agent.kind == "interactive" then
			local status = STATUS[agent.status] or { "● " .. tostring(agent.status), "Comment" }
			items[#items + 1] = {
				text = "external " .. (agent.name or "") .. " " .. (agent.cwd or ""),
				agent = agent,
				kind = "external",
				icon = status[1],
				icon_hl = status[2],
				name = agent.name,
				cwd = agent.cwd,
			}
		end
	end
	return items
end

local function format_item(item)
	local ret = {
		{ item.icon .. " ", item.icon_hl },
		{ item.name or "(unnamed)", "SnacksPickerLabel" },
		{ "  " },
		{ item.cwd or "", "SnacksPickerComment" },
	}
	if item.kind == "ide" then
		table.insert(ret, { "  [ide]", "SnacksPickerSpecial" })
	elseif item.kind == "external" then
		table.insert(ret, { "  [external]", "Comment" })
	end
	return ret
end

local function preview_item(ctx)
	if ctx.item.buf then
		return Snacks.picker.preview.file(ctx)
	end
	local agent = ctx.item.agent or {}
	ctx.preview:set_lines({
		"External Claude session -- not managed by this Neovim instance,",
		"so there's no terminal to preview or attach to. <CR> switches Neovim",
		"to its directory instead (a file explorer if nothing's open there).",
		"",
		"name:   " .. tostring(agent.name),
		"cwd:    " .. tostring(agent.cwd),
		"pid:    " .. tostring(agent.pid),
		"status: " .. tostring(agent.status),
	})
end

--- Open the session picker: every background session this Neovim started,
--- the claudecode.nvim IDE session if one is running, and any other
--- `claude` running loose elsewhere on the machine.
function M.open_picker()
	refresh_agents()

	local items = {}
	local ide = ide_item()
	if ide then
		items[#items + 1] = ide
	end
	vim.list_extend(items, background_items())
	vim.list_extend(items, external_items())

	if #items == 0 then
		vim.notify("claude: no sessions running -- :ClaudeSessionNew to start one", vim.log.levels.INFO)
		return
	end

	Snacks.picker.pick({
		source = "claude_sessions",
		title = "Claude sessions",
		items = items,
		format = format_item,
		preview = preview_item,
		confirm = function(picker, item)
			picker:close()
			if item.kind == "background" then
				M.show_session(item.session)
			elseif item.kind == "ide" then
				vim.cmd("ClaudeCodeFocus")
			else
				M.goto_external(item)
			end
		end,
		actions = {
			claude_kill = function(picker)
				local item = picker:current()
				if item and item.kind == "background" then
					vim.fn.jobstop(item.session.job_id)
					picker:refresh()
				elseif item then
					vim.notify("claude: can only kill sessions started from this Neovim", vim.log.levels.WARN)
				end
			end,
		},
		win = {
			input = { keys = { ["<c-x>"] = { "claude_kill", mode = { "n", "i" } } } },
			list = { keys = { ["<c-x>"] = "claude_kill" } },
		},
	})
end

--- Hide the IDE session's window if it's currently visible (unlike
--- <cmd>ClaudeCode<cr>, which toggles, this is a no-op when already
--- hidden -- a dedicated counterpart to <leader>ac's "show").
local function hide_ide_session()
	local ok, terminal = pcall(require, "claudecode.terminal")
	local buf = ok and terminal.get_active_terminal_bufnr()
	if buf and vim.fn.bufwinid(buf) ~= -1 then
		vim.cmd("ClaudeCode")
	end
end

return {
	keymaps = {
		-- claudecode.nvim: the single IDE-aware session (setup in plugins.lua).
		-- Sees open buffers/selections/diagnostics and understands @-mentions
		-- of files already open in Neovim.
		{ { "n" }, "<leader>ac", "<cmd>ClaudeCode<cr>", { desc = "Claude: show/toggle IDE session" } },
		{ { "n" }, "<leader>ah", hide_ide_session, { desc = "Claude: hide IDE session" } },
		{ { "n" }, "<leader>af", "<cmd>ClaudeCodeFocus<cr>", { desc = "Claude: focus IDE session" } },
		{ { "n" }, "<leader>ab", "<cmd>ClaudeCodeAdd %<cr>", { desc = "Claude: add current buffer" } },
		{ { "v" }, "<leader>as", "<cmd>ClaudeCodeSend<cr>", { desc = "Claude: send selection" } },
		{ { "n" }, "<leader>am", "<cmd>ClaudeCodeSelectModel<cr>", { desc = "Claude: select model" } },
		{ { "n" }, "<leader>aa", "<cmd>ClaudeCodeDiffAccept<cr>", { desc = "Claude: accept diff" } },
		{ { "n" }, "<leader>ad", "<cmd>ClaudeCodeDiffDeny<cr>", { desc = "Claude: deny diff" } },

		-- This module: any number of plain background sessions. New ones are
		-- started via :ClaudeSessionNew (no dedicated keymap) -- <C-f>
		-- (servery.nvim) covers "a new project/environment" now.
		{ { "n" }, "<leader>al", M.open_picker, { desc = "Claude: list sessions" } },
		{ { "n" }, "<leader>ap", M.toggle_panel, { desc = "Claude: toggle session panel" } },
		{ { "n" }, "<leader>ax", M.kill_current, { desc = "Claude: kill current session" } },
	},
	usercmds = {
		{
			"ClaudeSessionNew",
			function(opts)
				local dir = opts.args ~= "" and vim.fn.expand(opts.args) or nil
				local session = M.spawn_session(dir)
				if session then
					M.show_session(session)
				end
			end,
			{ nargs = "?", complete = "dir", desc = "Start a new background Claude session" },
		},
		{ "ClaudeSessionList", M.open_picker, { desc = "List Claude sessions" } },
		{ "ClaudeSessionPanel", M.toggle_panel, { desc = "Toggle the Claude session panel" } },
		{ "ClaudeSessionKill", M.kill_current, { desc = "Kill the current Claude session" } },
	},
}
