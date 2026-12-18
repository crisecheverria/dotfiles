-- Pictures in Titan's feed, with Neovim's own vim.ui.img (Kitty graphics
-- protocol). In Kitty only; loaded from plugins.lua.
--
-- Shown under their line, in rows kept free for them (virtual lines):
--   ![alt](path or https://…) in your messages and Claude's replies;
--   a picture's path typed in a message (a screenshot's, spaces as "\ ").
-- Not in a tool's output: titan.nvim gives its Markdown parser only the
-- feed's Markdown, and only that is read here.
--
-- vim.ui.img places a PNG at a screen cell, so the pictures are placed again
-- when the window scrolls or changes, and taken away when they would not fit
-- whole in their window, or a float covers them. Others are made PNG first
-- (svg: rsvg-convert, the rest: macOS's sips); links are fetched with curl. All of
-- it is kept in stdpath("cache")/titan-img.
--
-- A picture keeps its shape: the line_fontsize build forwards Kitty's answer
-- to "how big is a cell" (CSI 16 t) as a TermResponse; else cells are taken
-- as twice as high as wide.
local M = {}

local ns = vim.api.nvim_create_namespace("titan_img")
local MAX_ROWS = 24 -- the tallest a picture is drawn, in rows
local SCAN_EVERY = 200 -- ms between reads of a feed that changes
local dir = vim.fn.stdpath("cache") .. "/titan-img"
local PICTURE = { png = true, jpg = true, jpeg = true, gif = true, webp = true, svg = true }

local cell = { w = 10, h = 20 } -- one cell in pixels
local files = {} -- source -> { png, w, h, data? } | "pending" | false
local feeds = {} -- buf -> { items = { { row, src, cols, rows, offset } }, sig }
local shown = {} -- win:row:src -> { id, src, row, col, width, height }

local function supported()
	return vim.ui and vim.ui.img and type(vim.ui.img.set) == "function"
end

-- PNG width and height, from its header; nil when it is not a PNG.
local function png_size(path)
	local f = io.open(path, "rb")
	if not f then
		return
	end
	local head = f:read(24)
	f:close()
	if not head or #head < 24 or head:sub(1, 8) ~= "\137PNG\r\n\26\n" then
		return
	end
	local function u32(i)
		local a, b, c, d = head:byte(i, i + 3)
		return ((a * 256 + b) * 256 + c) * 256 + d
	end
	return u32(17), u32(21)
end

local function decode(src)
	src = src:gsub("^<(.*)>$", "%1"):gsub("%%(%x%x)", function(h)
		return string.char(tonumber(h, 16))
	end)
	if src:sub(1, 7) == "file://" then
		src = src:sub(8)
	end
	if src:sub(1, 2) == "~/" then
		src = (vim.uv.os_homedir() or "") .. src:sub(2)
	end
	return src
end

local schedule_all

-- Make `src` a PNG on disk, once; then lay the feeds out again.
local function prepare(src)
	if files[src] ~= nil then
		return
	end
	files[src] = "pending"
	vim.fn.mkdir(dir, "p")
	local hash = vim.fn.sha256(src):sub(1, 20)
	local function fail()
		files[src] = false
	end
	local function as_png(path)
		local w, h = png_size(path)
		if w then
			files[src] = { png = path, w = w, h = h }
			return schedule_all()
		end
		local out = dir .. "/" .. hash .. ".png"
		local f = io.open(path, "rb")
		local svg = path:lower():match("%.svg$") or (f and (f:read(256) or ""):find("<svg"))
		if f then
			f:close()
		end
		local cmd
		if svg then
			local rsvg = vim.fn.exepath("rsvg-convert")
			if rsvg == "" and vim.fn.executable("/opt/homebrew/bin/rsvg-convert") == 1 then
				rsvg = "/opt/homebrew/bin/rsvg-convert"
			end
			if rsvg == "" then
				return fail()
			end
			cmd = { rsvg, "-z", "2", "-o", out, path }
		else
			-- macOS's own converter: jpg, gif (first frame), webp, heic…
			cmd = { "/usr/bin/sips", "-s", "format", "png", path, "--out", out }
		end
		local ok = pcall(vim.system, cmd, {}, function(res)
			vim.schedule(function()
				local ow, oh = png_size(out)
				if res.code ~= 0 or not ow then
					return fail()
				end
				files[src] = { png = out, w = ow, h = oh }
				schedule_all()
			end)
		end)
		if not ok then
			fail()
		end
	end
	local path = decode(src)
	if path:match("^https?://") then
		local out = dir .. "/" .. hash
		if vim.uv.fs_stat(out) then
			return as_png(out)
		end
		local ok = pcall(vim.system, { "/usr/bin/curl", "-fsSL", "--max-time", "20", "-o", out, path }, {}, function(res)
			vim.schedule(function()
				if res.code ~= 0 then
					os.remove(out)
					return fail()
				end
				as_png(out)
			end)
		end)
		if not ok then
			fail()
		end
	elseif path:sub(1, 1) == "/" and vim.fn.filereadable(path) == 1 then
		as_png(path)
	else
		fail()
	end
end

-- Paths of pictures typed in a line (a screenshot's: spaces as "\ ").
local function typed_paths(line)
	local found = {}
	local held = line:gsub("\\ ", "\1")
	for raw in held:gmatch("(~?/[^%s'\"`<>%(%)%[%]]+)") do
		local path = raw:gsub("\1", " "):gsub("[%.,;:!%?]+$", "")
		if PICTURE[(path:match("%.(%w+)$") or ""):lower()] then
			found[#found + 1] = path
		end
	end
	return found
end

-- The feed's pictures: { row, src } in order, from its Markdown only.
local function find(buf)
	local ok, parser = pcall(vim.treesitter.get_parser, buf, "markdown")
	if not ok or not parser then
		return {}
	end
	local out, seen = {}, {}
	local function add(row, src)
		local key = row .. "\0" .. src
		if not seen[key] then
			seen[key] = true
			out[#out + 1] = { row = row, src = src }
		end
	end
	local trees = parser:parse(true) or {}
	local inline = parser:children().markdown_inline
	if inline then
		local okq, q = pcall(vim.treesitter.query.parse, "markdown_inline", "(image (link_destination) @url)")
		for _, tree in pairs(okq and inline:trees() or {}) do
			for _, node in q:iter_captures(tree:root(), buf) do
				add((node:start()), vim.treesitter.get_node_text(node, buf))
			end
		end
	end
	for _, tree in pairs(trees) do
		local first, _, last, last_col = tree:root():range()
		if last_col == 0 then
			last = last - 1
		end
		for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, first, last + 1, false)) do
			if not line:find("!%[") then
				for _, path in ipairs(typed_paths(line)) do
					add(first + i - 1, path)
				end
			end
		end
	end
	table.sort(out, function(a, b)
		return a.row < b.row
	end)
	return out
end

-- Width (in cells) the feed's text has: its narrowest window's.
local function text_width(buf)
	local width
	for _, win in ipairs(vim.fn.win_findbuf(buf)) do
		local info = vim.fn.getwininfo(win)[1]
		local w = info.width - info.textoff
		width = width and math.min(width, w) or w
	end
	return math.max(width or 80, 4)
end

-- Cells a picture takes: as wide as it is (no wider than the text), its
-- shape kept, at most MAX_ROWS high.
local function cells(file, width)
	local cols = math.max(1, math.min(width, math.ceil(file.w / cell.w)))
	local rows = math.max(1, math.ceil(cols * cell.w * file.h / file.w / cell.h))
	if rows > MAX_ROWS then
		rows = MAX_ROWS
		cols = math.max(1, math.floor(rows * cell.h * file.w / file.h / cell.w))
	end
	return cols, rows
end

-- Read the feed's pictures and keep rows free under their lines.
local function layout(buf)
	local feed = feeds[buf]
	if not feed or not vim.api.nvim_buf_is_valid(buf) then
		return
	end
	local width = text_width(buf)
	local items, sig, rows_at = {}, { width }, {}
	for _, it in ipairs(find(buf)) do
		local file = files[it.src]
		if file == nil then
			prepare(it.src)
			file = files[it.src]
		end
		if type(file) == "table" then
			it.cols, it.rows = cells(file, width)
			it.offset = rows_at[it.row] or 0
			rows_at[it.row] = it.offset + it.rows
			items[#items + 1] = it
			sig[#sig + 1] = it.row .. ":" .. it.src .. ":" .. it.cols .. "x" .. it.rows
		end
	end
	sig = table.concat(sig, "|")
	feed.items = items
	if sig == feed.sig then
		return
	end
	feed.sig = sig
	vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
	local count = vim.api.nvim_buf_line_count(buf)
	for row, n in pairs(rows_at) do
		if row < count then
			local lines = {}
			for i = 1, n do
				lines[i] = { { "", "" } }
			end
			vim.api.nvim_buf_set_extmark(buf, ns, row, 0, { virt_lines = lines })
		end
	end
end

local function covered(floats, row, col, width, height)
	for _, f in ipairs(floats) do
		if row <= f.bot and row + height - 1 >= f.top and col <= f.right and col + width - 1 >= f.left then
			return true
		end
	end
	return false
end

local function bytes(file)
	if not file.data then
		local f = io.open(file.png, "rb")
		file.data = f and f:read("*a") or nil
		if f then
			f:close()
		end
	end
	return file.data
end

-- Place every picture that fits whole in its window; take the rest away.
local function draw()
	local want, floats, wins = {}, {}, vim.api.nvim_tabpage_list_wins(0)
	for _, win in ipairs(wins) do
		if vim.api.nvim_win_get_config(win).relative ~= "" then
			local i = vim.fn.getwininfo(win)[1]
			if i then
				floats[#floats + 1] = { top = i.winrow, bot = i.winrow + i.height, left = i.wincol, right = i.wincol + i.width }
			end
		end
	end
	for _, win in ipairs(wins) do
		local feed = feeds[vim.api.nvim_win_get_buf(win)]
		if feed and feed.items and vim.api.nvim_win_get_config(win).relative == "" then
			local info = vim.fn.getwininfo(win)[1]
			local bot = info.winrow + info.height - 1
			for _, it in ipairs(feed.items) do
				local pos = vim.fn.screenpos(win, it.row + 1, 1)
				if pos.row > 0 then
					-- The line's own rows, without the ones kept for pictures.
					local h = vim.api.nvim_win_text_height(win, { start_row = it.row, end_row = it.row })
					-- (fill: rows above the line, which screenpos is already past)
					local row = pos.row + h.all - h.fill + it.offset
					local col = info.wincol + info.textoff
					if row >= info.winrow and row + it.rows - 1 <= bot and not covered(floats, row, col, it.cols, it.rows) then
						want[win .. ":" .. it.row .. ":" .. it.offset .. ":" .. it.src] =
							{ src = it.src, row = row, col = col, width = it.cols, height = it.rows }
					end
				end
			end
		end
	end
	for key, s in pairs(shown) do
		local w = want[key]
		if not w or w.width ~= s.width or w.height ~= s.height then
			pcall(vim.ui.img.del, s.id)
			shown[key] = nil
		end
	end
	for key, w in pairs(want) do
		local s = shown[key]
		if s then
			if s.row ~= w.row or s.col ~= w.col then
				pcall(vim.ui.img.set, s.id, { row = w.row, col = w.col })
				s.row, s.col = w.row, w.col
			end
		else
			local data = bytes(files[w.src])
			local ok, id = pcall(vim.ui.img.set, data or "", { row = w.row, col = w.col, width = w.width, height = w.height })
			if data and ok then
				w.id = id
				shown[key] = w
			end
		end
	end
end

local pending
local function schedule_draw()
	if pending then
		return
	end
	pending = true
	vim.defer_fn(function()
		pending = false
		draw()
	end, 20)
end

function schedule_all()
	for buf in pairs(feeds) do
		layout(buf)
	end
	schedule_draw()
end

-- Everything placed again (the terminal clears pictures with the screen).
local function redraw_all()
	for key, s in pairs(shown) do
		pcall(vim.ui.img.del, s.id)
		shown[key] = nil
	end
	schedule_all()
end

local function watch(buf)
	if feeds[buf] then
		return
	end
	feeds[buf] = {}
	local timer
	vim.api.nvim_buf_attach(buf, false, {
		on_lines = function()
			if not feeds[buf] then
				return true
			end
			if not timer then
				timer = vim.defer_fn(function()
					timer = nil
					layout(buf)
					schedule_draw()
				end, SCAN_EVERY)
			end
		end,
		on_detach = function()
			feeds[buf] = nil
		end,
	})
	vim.api.nvim_create_autocmd({ "BufWipeout", "FileType" }, {
		buffer = buf,
		callback = function(ev)
			if ev.event == "FileType" and vim.bo[buf].filetype == "titan" then
				return
			end
			feeds[buf] = nil
			pcall(vim.api.nvim_buf_clear_namespace, buf, ns, 0, -1)
			schedule_draw()
			return true
		end,
	})
	vim.defer_fn(function()
		layout(buf)
		schedule_draw()
	end, SCAN_EVERY)
end

local function ask_cell()
	pcall(vim.api.nvim_ui_send, "\27[16t")
end

function M.setup()
	if not supported() then
		return
	end
	local group = vim.api.nvim_create_augroup("titan_img", { clear = true })
	vim.api.nvim_create_autocmd("FileType", {
		group = group,
		pattern = "titan",
		callback = function(ev)
			watch(ev.buf)
		end,
	})
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.bo[buf].filetype == "titan" then
			watch(buf)
		end
	end
	vim.api.nvim_create_autocmd(
		{ "WinScrolled", "WinResized", "WinClosed", "BufWinEnter", "BufWinLeave", "TabEnter", "WinNew" },
		{ group = group, callback = schedule_draw }
	)
	vim.api.nvim_create_autocmd({ "VimResized", "FocusGained" }, {
		group = group,
		callback = function()
			ask_cell()
			redraw_all()
		end,
	})
	vim.api.nvim_create_autocmd("TermResponse", {
		group = group,
		callback = function(ev)
			local h, w = (ev.data and ev.data.sequence or ""):match("^\27%[6;(%d+);(%d+)t$")
			h, w = tonumber(h), tonumber(w)
			if h and w and h > 0 and w > 0 and (h ~= cell.h or w ~= cell.w) then
				cell.h, cell.w = h, w
				for _, feed in pairs(feeds) do
					feed.sig = nil
				end
				redraw_all()
			end
		end,
	})
	ask_cell()
end

-- For checks.
M._feeds, M._shown, M._files, M._cell, M._draw, M._layout = feeds, shown, files, cell, draw, layout

return M
