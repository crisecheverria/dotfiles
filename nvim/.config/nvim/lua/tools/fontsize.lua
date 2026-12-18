-- Big Markdown headings through Neovim itself, with the line_fontsize build
-- (~/personal/nvim-fontsize, installed to ~/.local/nvim-fontsize; Kitty shells
-- put it first in PATH). Neovim gives a marked line twice the rows and half the
-- width, so splits, the cursor and the text under a heading stay right, and the
-- terminal UI draws it with Kitty's OSC 66. Any other nvim lacks the
-- `line_fontsize` extmark key, and then this does nothing.
--
--   Markdown files: `#` and `##` headings (underlined ones too), kept up to
--   date while editing.
--   Titan's feed: `#` and `##` in your messages and Claude's replies.
--   md-render previews (;mp): its own OSC 66 painting is turned off and its
--   `#` and `##` lines are marked instead.
local M = {}

local ns = vim.api.nvim_create_namespace("tools_fontsize")
local SIZE = 2
local MAX_LEVEL = 2

function M.supported()
	if M._supported == nil then
		local buf = vim.api.nvim_create_buf(false, true)
		M._supported = pcall(vim.api.nvim_buf_set_extmark, buf, ns, 0, 0, { line_fontsize = SIZE })
		vim.api.nvim_buf_delete(buf, { force = true })
	end
	return M._supported
end

local function mark(buf, rows)
	if not vim.api.nvim_buf_is_valid(buf) then
		return
	end
	vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
	local count = vim.api.nvim_buf_line_count(buf)
	for _, row in ipairs(rows) do
		if row < count then
			vim.api.nvim_buf_set_extmark(buf, ns, row, 0, { line_fontsize = SIZE })
		end
	end
end

-- `#` and underlined (setext) headings, from the Markdown parser, so code
-- blocks and front matter are left alone. An underline is not marked: it is
-- concealed by render-markdown, or is the plain row under the heading.
local LEVEL = {
	atx_h1_marker = 1, atx_h2_marker = 2, atx_h3_marker = 3,
	atx_h4_marker = 4, atx_h5_marker = 5, atx_h6_marker = 6,
	setext_h1_underline = 1, setext_h2_underline = 2,
}

local function scan(buf)
	local ok, parser = pcall(vim.treesitter.get_parser, buf, "markdown")
	if not ok or not parser then
		return
	end
	local rows = {}
	local function walk(node)
		for child in node:iter_children() do
			local kind = child:type()
			if kind == "atx_heading" or kind == "setext_heading" then
				local level, underline
				for part in child:iter_children() do
					level = level or LEVEL[part:type()]
					if part:type():match("^setext_h%d_underline$") then
						underline = part:start()
					end
				end
				if level and level <= MAX_LEVEL then
					local first = child:start()
					for row = first, math.max(first, (underline or first + 1) - 1) do
						rows[#rows + 1] = row
					end
				end
			elseif kind == "section" or kind == "document" then
				walk(child)
			end
		end
	end
	-- true: every region (Titan's feed gives the parser several); with none
	-- given, a parser with regions parses nothing.
	for _, tree in pairs(parser:parse(true) or {}) do
		walk(tree:root())
	end
	mark(buf, rows)
end

-- md-render keeps each rendered line's highlight groups; a heading line carries
-- MdRenderH<level>, every line of a wrapped heading included.
local function from_content(win, content)
	if not (win and content and content.highlights and vim.api.nvim_win_is_valid(win)) then
		return
	end
	local rows = {}
	for _, entry in ipairs(content.highlights) do
		for _, group in ipairs(entry.groups or {}) do
			local level = tonumber((group.hl or ""):match("^MdRenderH(%d)$"))
			if level and level <= MAX_LEVEL then
				rows[#rows + 1] = entry.line
				break
			end
		end
	end
	mark(vim.api.nvim_win_get_buf(win), rows)
end

local function md_render()
	local ok, text_size = pcall(require, "md-render.text_size")
	if not ok or text_size._tools_fontsize then
		return
	end
	text_size._tools_fontsize = true
	text_size.setup({ enabled = false })
	local attach, refresh = text_size.attach, text_size.refresh
	text_size.attach = function(win, content)
		from_content(win, content)
		return attach(win, content)
	end
	text_size.refresh = function(state, win, content)
		from_content(win, content)
		return refresh(state, win, content)
	end
end

-- Titan's feed (filetype "titan"): titan.nvim gives its Markdown parser only
-- the feed's Markdown (your messages, Claude's replies), so a `# comment` in a
-- tool's output stays plain. The feed changes from titand, not from typing:
-- its lines are watched, and scanned at most every FEED_EVERY ms.
local FEED_EVERY = 150

local function feed(buf)
	if vim.b[buf].tools_fontsize_feed then
		return
	end
	vim.b[buf].tools_fontsize_feed = true
	local timer
	local function later()
		if timer then
			return
		end
		timer = vim.defer_fn(function()
			timer = nil
			if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == "titan" then
				scan(buf)
			end
		end, FEED_EVERY)
	end
	vim.api.nvim_buf_attach(buf, false, {
		on_lines = function()
			if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].filetype ~= "titan" then
				return true
			end
			later()
		end,
	})
	later()
end

function M.setup()
	if not M.supported() then
		return
	end
	md_render()
	local group = vim.api.nvim_create_augroup("tools_fontsize", { clear = true })
	vim.api.nvim_create_autocmd("FileType", {
		group = group,
		pattern = "titan",
		callback = function(ev)
			feed(ev.buf)
		end,
	})
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.bo[buf].filetype == "titan" then
			feed(buf)
		end
	end
	vim.api.nvim_create_autocmd("FileType", {
		group = group,
		pattern = "markdown",
		callback = function(ev)
			if vim.b[ev.buf].md_render or vim.bo[ev.buf].buftype ~= "" and vim.bo[ev.buf].buftype ~= "acwrite" then
				return
			end
			scan(ev.buf)
			vim.api.nvim_clear_autocmds({ group = group, buffer = ev.buf })
			vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "BufReadPost" }, {
				group = group,
				buffer = ev.buf,
				callback = function()
					if vim.bo[ev.buf].filetype == "markdown" then
						scan(ev.buf)
					else
						vim.api.nvim_buf_clear_namespace(ev.buf, ns, 0, -1)
					end
				end,
			})
		end,
	})
end

return M
