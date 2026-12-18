-- Titan's session panes read with md-render.nvim, in Kitty only: the whole
-- conversation as Markdown, headings drawn bigger with Kitty's text sizing
-- protocol (OSC 66), as wide as the window. What mddog does for the pane
-- under Rex.
--
-- A session's conversation window (its feed) shows the preview by default,
-- unless setup({ auto = false }): then only ;mp opens it (with the
-- line_fontsize build the feed itself has big headings; lua/tools/fontsize.lua).
-- It is written again as a reply comes and when one is done. When Claude
-- waits on you (a permission or a question) the pane shows the feed, where
-- a / A / d answer, and goes back to the preview after the next reply.
--
-- ;mp in the pane (or its prompt) switches between the preview and the feed;
-- in another Markdown file it is :MdRender toggle.
--
-- titan.nvim has no hook for this, so its view's refresh/live (called by
-- the feed on each reply, as mddog's pane needs) are wrapped. Loaded from
-- plugins.lua after titan.nvim's setup.

local M = {}

-- md-render's text uses the whole window (its default caps it at 80 columns).
-- No margin to center it: a margin is a window option, and :vsplit copies it.
vim.g.md_render_max_width = 10000
local LIVE_EVERY = 500 -- ms between writes of a reply being written

-- feed buf -> true: ;mp put the feed back, so it stays until ;mp again.
local raw = {}
-- feed buf -> true: shown because Claude waits on you; preview after the next reply.
local waiting = {}
-- key -> the conversation as last fetched; key -> { text, timer } of a reply being written.
local base, live = {}, {}

local function state()
	local ok, State = pcall(require, "titan.state")
	return ok and State or nil
end

-- The session of buffer `buf` (its feed or its prompt): key, feed.
local function session_of(buf)
	local State = state()
	for k, f in pairs(State and State.feeds or {}) do
		if f.buf == buf or f.prompt == buf then
			return k, f
		end
	end
end

local function file_of(key)
	return require("titan.mddog").dir() .. "/" .. key:gsub("[^%w%-_]", "_") .. "-kitty.md"
end

-- Windows showing session `key`'s preview.
local function previews(key)
	local out = {}
	for _, win in ipairs(vim.api.nvim_list_wins()) do
		if vim.w[win].titan_md_key == key then
			out[#out + 1] = win
		end
	end
	return out
end

-- `text` in the session's .md buffer, which md-render redraws when it
-- changes; a preview at its end stays at the end.
local function put(key, text)
	local file = file_of(key)
	local f = io.open(file, "w")
	if f then
		f:write(require("titan.mddog").local_images(text))
		f:close()
	end
	local buf = vim.fn.bufnr(file)
	if buf == -1 or not vim.api.nvim_buf_is_loaded(buf) then
		return
	end
	local ends = {}
	for _, win in ipairs(previews(key)) do
		local last = vim.api.nvim_buf_line_count(vim.api.nvim_win_get_buf(win))
		ends[win] = vim.api.nvim_win_get_cursor(win)[1] >= last - 1
	end
	-- Lines set, not :edit!, which md-render (nvim_buf_attach on_lines) misses.
	local lines = vim.fn.readfile(file)
	vim.bo[buf].modifiable = true
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].modified = false
	vim.defer_fn(function()
		for win, at_end in pairs(ends) do
			if at_end and vim.api.nvim_win_is_valid(win) then
				local b = vim.api.nvim_win_get_buf(win)
				pcall(vim.api.nvim_win_set_cursor, win, { vim.api.nvim_buf_line_count(b), 0 })
			end
		end
	end, 200)
end

-- The session's whole conversation, fetched, written, then `done(file)`.
local function fetch(key, done)
	require("titan.conversation").whole(key, function(text)
		if type(text) ~= "string" then
			return
		end
		base[key] = text
		put(key, text)
		if done then
			done(file_of(key))
		end
	end)
end

-- Window `win`, showing session `key`'s feed, shows its preview instead.
function M.show(win, key, feed)
	fetch(key, function(file)
		if not (vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == feed.buf) then
			return
		end
		vim.api.nvim_win_call(win, function()
			vim.cmd.edit({ vim.fn.fnameescape(file), bang = true, mods = { silent = true, keepalt = true } })
			vim.bo.buflisted = false
			vim.cmd("MdRender toggle")
			vim.cmd("normal! G")
		end)
		vim.w[win].titan_md_feed, vim.w[win].titan_md_key = feed.buf, key
	end)
end

-- Window `win` shows its session's feed again.
function M.hide(win)
	local feed_buf = vim.w[win].titan_md_feed
	if not feed_buf then
		return
	end
	vim.w[win].titan_md_feed, vim.w[win].titan_md_key = nil, nil
	vim.api.nvim_win_call(win, function()
		pcall(vim.cmd, "MdRender toggle") -- the preview closes; the .md file shows
	end)
	if vim.api.nvim_buf_is_valid(feed_buf) then
		-- The .md buffer stays loaded, hidden: deleting it closes the window.
		vim.api.nvim_win_set_buf(win, feed_buf)
	end
end

-- The window showing `feed` in this tab, else `win`.
local function feed_win(feed, win)
	if vim.api.nvim_win_get_buf(win) == feed.buf then
		return win
	end
	for _, w in ipairs(vim.fn.win_findbuf(feed.buf)) do
		if vim.api.nvim_win_get_tabpage(w) == vim.api.nvim_get_current_tabpage() then
			return w
		end
	end
	return win
end

-- ;mp
function M.toggle()
	local win = vim.api.nvim_get_current_win()
	local feed_buf = vim.w[win].titan_md_feed
	if feed_buf then
		raw[feed_buf], waiting[feed_buf] = true, nil
		return M.hide(win)
	end
	local key, feed = session_of(vim.api.nvim_get_current_buf())
	if not key then
		return vim.cmd("MdRender toggle")
	end
	local target = feed_win(feed, win)
	if vim.w[target].titan_md_feed then
		raw[feed.buf] = true
		return M.hide(target)
	end
	raw[feed.buf], waiting[feed.buf] = nil, nil
	M.show(target, key, feed)
end

-- Whether session `feed` waits on you: a permission or a question.
local function asks(feed)
	return feed and type(feed.asks) == "table" and next(feed.asks) ~= nil
end

-- A feed coming into a window shows its preview, unless ;mp put it there or
-- Claude waits on you.
local function maybe_show(win)
	if not M.auto or not vim.api.nvim_win_is_valid(win) or vim.w[win].titan_md_feed then
		return
	end
	local key, feed = session_of(vim.api.nvim_win_get_buf(win))
	if key and feed.buf == vim.api.nvim_win_get_buf(win) and not raw[feed.buf] and not asks(feed) then
		M.show(win, key, feed)
	end
end

M.auto = true

function M.setup(opts)
	M.auto = not (opts and opts.auto == false)
	if not state() then
		return
	end
	local group = vim.api.nvim_create_augroup("titan_md", { clear = true })
	vim.api.nvim_create_autocmd("BufWinEnter", {
		group = group,
		callback = function()
			local win = vim.api.nvim_get_current_win()
			vim.schedule(function()
				maybe_show(win)
			end)
		end,
	})

	-- The feed calls these on each reply (refresh: done, live: being written).
	local View = require("titan.view")
	local refresh, on_live = View.refresh, View.live
	View.refresh = function(key, ...)
		refresh(key, ...)
		if live[key] then
			live[key].text = nil
		end
		local feed = (state().feeds or {})[key]
		if feed and waiting[feed.buf] and not asks(feed) then
			waiting[feed.buf] = nil
			for _, win in ipairs(vim.fn.win_findbuf(feed.buf)) do
				M.show(win, key, feed)
			end
		elseif #previews(key) > 0 then
			fetch(key)
		end
	end
	View.live = function(key, text, ...)
		on_live(key, text, ...)
		if #previews(key) == 0 or type(text) ~= "string" or text == "" then
			return
		end
		live[key] = live[key] or {}
		local l = live[key]
		l.text = text
		if l.timer then
			return
		end
		l.timer = vim.defer_fn(function()
			l.timer = nil
			if l.text and #previews(key) > 0 then
				put(key, View.with_live(base[key] or "", l.text))
			end
		end, LIVE_EVERY)
	end

	-- Claude waiting on you: the feed, where a / A / d answer.
	local timer = vim.uv.new_timer()
	timer:start(500, 500, vim.schedule_wrap(function()
		local State = state()
		for _, win in ipairs(vim.api.nvim_list_wins()) do
			local key = vim.w[win].titan_md_key
			local feed = key and State.feeds[key]
			if asks(feed) then
				waiting[feed.buf] = true
				M.hide(win)
				vim.notify("Titan: Claude waits on you; answer in the conversation (a allow · A always · d deny)")
			end
		end
	end))

	-- Session panes open before this ran.
	for _, win in ipairs(vim.api.nvim_list_wins()) do
		maybe_show(win)
	end
end

return M
