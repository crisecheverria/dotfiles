-- Claude integration via `claude -p` (non-interactive, streams stdout).
-- Runs with --permission-mode acceptEdits, so it can edit/create files
-- without a TTY to prompt for approval.
-- Contributes: usercmds (:AIChat, :AIStop).
-- :AIChat opens a >>>user / <<<assistant split.
-- Shows a live status line (thinking, tool in use, elapsed time) under the
-- reply and signals progress via Terminal command OSC 9;4. Distinct from `claudecode.nvim`
-- (plugins.lua) which wraps the interactive Claude Code TUI.
-- Disable if you don't want the `claude` CLI wired into Neovim.

local active_job = nil
local active_spinner = nil
local spinner_ns = vim.api.nvim_create_namespace("ai_spinner")
local spinner_frames = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }

local function osc(seq)
	io.write(string.format("\x1b]%s\x1b\\", seq))
end

local function start_progress()
	osc("9;4;3;0")
end

local function stop_progress()
	osc("9;4;0;0")
end

local function clear_spinner()
	if not active_spinner then
		return
	end
	if active_spinner.timer then
		active_spinner.timer:stop()
		active_spinner.timer:close()
	end
	if active_spinner.buf and vim.api.nvim_buf_is_valid(active_spinner.buf) then
		vim.api.nvim_buf_clear_namespace(active_spinner.buf, spinner_ns, 0, -1)
	end
	active_spinner = nil
end

local function start_spinner(buf, state)
	clear_spinner()
	local frame = 1
	local started = vim.uv.now()
	local function tick()
		if not vim.api.nvim_buf_is_valid(buf) then
			clear_spinner()
			return
		end
		local secs = math.floor((vim.uv.now() - started) / 1000)
		local row = math.min(state.row, vim.api.nvim_buf_line_count(buf) - 1)
		vim.api.nvim_buf_set_extmark(buf, spinner_ns, row, 0, {
			id = 1,
			virt_lines = {
				{ { string.format("%s %s · %ds", spinner_frames[frame], state.status, secs), "Comment" } },
			},
		})
		frame = frame % #spinner_frames + 1
	end
	tick()
	local timer = vim.uv.new_timer()
	timer:start(80, 80, vim.schedule_wrap(tick))
	active_spinner = { buf = buf, timer = timer }
end

local function cancel()
	if active_job then
		vim.fn.jobstop(active_job)
		active_job = nil
	end
	clear_spinner()
	stop_progress()
end

local function shorten(text, max)
	text = (text or ""):gsub("%s+", " ")
	if #text > max then
		return text:sub(1, max - 1) .. "…"
	end
	return text
end

local tool_verbs = {
	Read = "Reading",
	Edit = "Editing",
	MultiEdit = "Editing",
	Write = "Writing",
	NotebookEdit = "Editing",
	Bash = "Running",
	Grep = "Searching",
	Glob = "Finding files",
	WebFetch = "Fetching",
	WebSearch = "Searching the web",
	Task = "Delegating",
	Agent = "Delegating",
	TodoWrite = "Updating tasks",
}

local function tool_status(name, input)
	input = input or {}
	local verb = tool_verbs[name] or ("Using " .. name)
	local detail = input.file_path and vim.fn.fnamemodify(input.file_path, ":t")
		or input.description
		or input.command
		or input.pattern
		or input.url
		or input.query
	if detail then
		return verb .. " " .. shorten(detail, 50)
	end
	return verb
end

local function stream_to_buf(buf, start_row, prompt, on_done)
	cancel()
	local state = { row = start_row, status = "Starting" }
	local partial = ""
	local pending = ""
	local stderr = {}

	local function append_text(text)
		if not vim.api.nvim_buf_is_valid(buf) then
			return
		end
		local pieces = vim.split(text, "\n", { plain = true })
		for i, piece in ipairs(pieces) do
			if i == 1 then
				partial = partial .. piece
				vim.api.nvim_buf_set_lines(buf, state.row, state.row + 1, false, { partial })
			else
				state.row = state.row + 1
				partial = piece
				vim.api.nvim_buf_set_lines(buf, state.row, state.row, false, { partial })
			end
		end
	end

	local function handle_event(e)
		if e.type == "stream_event" then
			local ev = e.event or {}
			if ev.type == "content_block_start" then
				local block = ev.content_block or {}
				if block.type == "thinking" then
					state.status = "Thinking"
				elseif block.type == "text" then
					state.status = "Writing reply"
				elseif block.type == "tool_use" then
					state.status = tool_status(block.name)
				end
			elseif ev.type == "content_block_delta" and ev.delta and ev.delta.type == "text_delta" then
				append_text(ev.delta.text)
			end
		elseif e.type == "assistant" then
			for _, block in ipairs((e.message or {}).content or {}) do
				if block.type == "tool_use" then
					state.status = tool_status(block.name, block.input)
				end
			end
		elseif e.type == "user" then
			state.status = "Thinking"
		elseif e.type == "result" and e.is_error then
			append_text("\n\n**Error:** " .. tostring(e.result or e.subtype))
		end
	end

	start_progress()
	start_spinner(buf, state)

	active_job = vim.fn.jobstart({
		"claude",
		"-p",
		prompt,
		"--permission-mode",
		"acceptEdits",
		"--output-format",
		"stream-json",
		"--verbose",
		"--include-partial-messages",
	}, {
		on_stdout = function(_, data)
			vim.schedule(function()
				for i, chunk in ipairs(data) do
					local line = i == 1 and pending .. chunk or chunk
					if i == #data then
						pending = line
					elseif line ~= "" then
						local ok, event = pcall(vim.json.decode, line, { luanil = { object = true, array = true } })
						if ok and type(event) == "table" then
							handle_event(event)
						end
					end
				end
			end)
		end,
		on_stderr = function(_, data)
			vim.list_extend(stderr, data)
		end,
		on_exit = function(_, code)
			vim.schedule(function()
				stop_progress()
				clear_spinner()
				active_job = nil
				local err = vim.trim(table.concat(stderr, "\n"))
				if code ~= 0 and err ~= "" then
					append_text("\n\n**Error:** " .. err)
				end
				if on_done then
					on_done(code)
				end
			end)
		end,
	})
end

local function get_selection(opts)
	if opts.range == 0 then
		return nil
	end
	local ok, lines = pcall(vim.fn.getregion, vim.fn.getpos("'<"), vim.fn.getpos("'>"), { mode = vim.fn.visualmode() })
	if not ok or #lines == 0 then
		return nil
	end
	return table.concat(lines, "\n")
end

-- Chat
local chat = { buf = nil, win = nil }

local function chat_submit()
	local buf = chat.buf
	if not buf or not vim.api.nvim_buf_is_valid(buf) then
		return
	end

	local all_lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local parts = {}
	local role = nil
	local text = {}

	for _, line in ipairs(all_lines) do
		if line:match("^>>> user$") then
			if role and #text > 0 then
				local prefix = role == "user" and "User" or "Assistant"
				local content = table.concat(text, "\n"):match("^%s*(.-)%s*$")
				if content ~= "" then
					table.insert(parts, prefix .. ": " .. content)
				end
			end
			role = "user"
			text = {}
		elseif line:match("^<<< assistant$") then
			if role and #text > 0 then
				local prefix = role == "user" and "User" or "Assistant"
				local content = table.concat(text, "\n"):match("^%s*(.-)%s*$")
				if content ~= "" then
					table.insert(parts, prefix .. ": " .. content)
				end
			end
			role = "assistant"
			text = {}
		elseif role then
			table.insert(text, line)
		end
	end

	if role and #text > 0 then
		local prefix = role == "user" and "User" or "Assistant"
		local content = table.concat(text, "\n"):match("^%s*(.-)%s*$")
		if content ~= "" then
			table.insert(parts, prefix .. ": " .. content)
		end
	end

	if #parts == 0 then
		return
	end

	local prompt = table.concat(parts, "\n\n")
	local row = vim.api.nvim_buf_line_count(buf)
	vim.api.nvim_buf_set_lines(buf, row, row, false, { "", "<<< assistant", "" })

	stream_to_buf(buf, row + 2, prompt, function()
		if vim.api.nvim_buf_is_valid(buf) then
			local total = vim.api.nvim_buf_line_count(buf)
			vim.api.nvim_buf_set_lines(buf, total, total, false, { "", ">>> user", "" })
			if chat.win and vim.api.nvim_win_is_valid(chat.win) then
				vim.api.nvim_win_set_cursor(chat.win, { total + 3, 0 })
				vim.cmd("startinsert")
			end
		end
	end)
end

local function ensure_chat_buf()
	if chat.buf and vim.api.nvim_buf_is_valid(chat.buf) then
		return
	end

	chat.buf = vim.api.nvim_create_buf(false, true)
	vim.bo[chat.buf].filetype = "markdown"
	vim.bo[chat.buf].bufhidden = "hide"
	vim.bo[chat.buf].swapfile = false
	pcall(vim.api.nvim_buf_set_name, chat.buf, "ai-chat")

	vim.keymap.set("n", "<CR>", chat_submit, { buffer = chat.buf, desc = "Submit to Claude" })
	vim.keymap.set("n", "q", function()
		if chat.win and vim.api.nvim_win_is_valid(chat.win) then
			vim.api.nvim_win_close(chat.win, false)
			chat.win = nil
		end
	end, { buffer = chat.buf, desc = "Close chat" })
end

local function ensure_chat_win()
	if chat.win and vim.api.nvim_win_is_valid(chat.win) then
		vim.api.nvim_set_current_win(chat.win)
		return
	end

	vim.cmd("botright 20split")
	chat.win = vim.api.nvim_get_current_win()
	vim.api.nvim_win_set_buf(chat.win, chat.buf)
	vim.wo[chat.win].conceallevel = 2
	vim.wo[chat.win].concealcursor = "nc"
end

-- :AIChat [prompt] - open chat split, optionally with selection + prompt
local function ai_chat(opts)
	local selection = get_selection(opts)
	local instruction = opts.args

	local src_path, src_range, src_ft
	if selection then
		local name = vim.api.nvim_buf_get_name(0)
		if name ~= "" then
			src_path = vim.fn.fnamemodify(name, ":.")
		end
		src_range = string.format("L%d-%d", opts.line1, opts.line2)
		src_ft = vim.bo.filetype
	end

	ensure_chat_buf()

	local lines = { ">>> user", "" }
	local pos = 2
	if selection then
		if src_path then
			table.insert(lines, pos, string.format("File: %s (%s)", src_path, src_range))
		else
			table.insert(lines, pos, string.format("Selection: %s", src_range))
		end
		pos = pos + 1
		table.insert(lines, pos, "")
		pos = pos + 1
		table.insert(lines, pos, "```" .. (src_ft or ""))
		pos = pos + 1
		for _, l in ipairs(vim.split(selection, "\n")) do
			table.insert(lines, pos, l)
			pos = pos + 1
		end
		table.insert(lines, pos, "```")
		pos = pos + 1
		if instruction ~= "" then
			table.insert(lines, pos, "")
			pos = pos + 1
			table.insert(lines, pos, instruction)
		end
	elseif instruction ~= "" then
		table.insert(lines, pos, instruction)
	end

	local existing = vim.api.nvim_buf_get_lines(chat.buf, 0, 1, false)
	if existing[1] and existing[1] ~= "" then
		local row = vim.api.nvim_buf_line_count(chat.buf)
		vim.api.nvim_buf_set_lines(chat.buf, row, row, false, lines)
	else
		vim.api.nvim_buf_set_lines(chat.buf, 0, -1, false, lines)
	end

	ensure_chat_win()

	local total = vim.api.nvim_buf_line_count(chat.buf)
	vim.api.nvim_win_set_cursor(chat.win, { total, 0 })

	if selection or instruction ~= "" then
		chat_submit()
	else
		vim.cmd("startinsert")
	end
end

return {
	usercmds = {
		{ "AIChat", ai_chat, { range = true, nargs = "?" } },
		{ "AIStop", cancel, {} },
	},
}
