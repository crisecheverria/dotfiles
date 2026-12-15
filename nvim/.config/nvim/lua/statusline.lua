-- Custom statusline builder (no plugin).
-- Contributes: options (sets `statusline` and `statuscolumn`).
-- Renders: mode | folder | git branch (cached async) | filename | diagnostics E/W |
-- file status | Titan sessions waiting | filetype | line count.
-- Disable to fall back to Neovim's default statusline.

local mode_names = {
	n = "N",
	no = "N",
	i = "I",
	ic = "I",
	v = "V",
	V = "V",
	["\22"] = "V",
	s = "S",
	S = "S",
	["\19"] = "S",
	R = "R",
	Rv = "R",
	c = "C",
	t = "T",
}

-- The window whose status line is being drawn (each window draws its own, and
-- the current one may be another), and its buffer.
local function drawn_win()
	local win = vim.g.statusline_winid
	if not win or not vim.api.nvim_win_is_valid(win) then
		win = vim.api.nvim_get_current_win()
	end
	return win, vim.api.nvim_win_get_buf(win)
end

-- The folder a window works in: its buffer's own (:bcd, Neovim 0.13, as
-- titan.nvim's feeds use), else the window's (:lcd/:tcd). getcwd() of a
-- window doesn't see a buffer's folder, so that is asked first.
local has_bcd = vim.fn.exists(":bcd") == 2
local function cwd_of(win, buf)
	if has_bcd and vim.fn.haslocaldir(-1, -1, buf) == 1 then
		return vim.fn.getcwd(-1, -1, buf)
	end
	-- getcwd() takes a window number and a tab number: a window ID alone
	-- only works for windows in the current tab.
	local tab, nr = unpack(vim.fn.win_id2tabwin(win))
	return vim.fn.getcwd(nr, tab)
end

-- A window's folder for git: its file's folder, else the folder it works in.
local function win_dir(win, buf)
	if vim.bo[buf].buftype == "" then
		local name = vim.api.nvim_buf_get_name(buf)
		local dir = name ~= "" and vim.fn.fnamemodify(name, ":p:h") or ""
		if dir ~= "" and vim.fn.isdirectory(dir) == 1 then
			return dir
		end
	end
	return cwd_of(win, buf)
end

-- Branch per folder, looked up async; nil = not asked yet.
local branches, asking = {}, {}

local function update_branch(dir)
	if asking[dir] then
		return
	end
	asking[dir] = true
	vim.system({ "git", "-C", dir, "branch", "--show-current" }, { text = true }, function(result)
		vim.schedule(function()
			asking[dir] = nil
			local branch = ""
			if result.code == 0 and result.stdout ~= "" then
				branch = result.stdout:gsub("\n", "")
				if #branch > 30 then
					branch = branch:sub(1, 30) .. "..."
				end
				branch = " " .. branch .. " |"
			end
			if branches[dir] ~= branch then
				branches[dir] = branch
				vim.cmd("redrawstatus!")
			end
		end)
	end)
end

-- Ask again for every folder on screen: a checkout or :tcd may have moved them.
vim.api.nvim_create_autocmd({ "BufEnter", "FocusGained", "DirChanged" }, {
	callback = function()
		for _, win in ipairs(vim.api.nvim_list_wins()) do
			-- Never let the branch lookup break what fired the event.
			pcall(function()
				update_branch(win_dir(win, vim.api.nvim_win_get_buf(win)))
			end)
		end
	end,
})

local function git_branch(win, buf)
	local dir = win_dir(win, buf)
	if branches[dir] == nil then
		update_branch(dir)
	end
	return branches[dir] or ""
end

local function diagnostics(buf)
	local e = #vim.diagnostic.get(buf, { severity = vim.diagnostic.severity.ERROR })
	local w = #vim.diagnostic.get(buf, { severity = vim.diagnostic.severity.WARN })
	local parts = {}
	if e > 0 then
		table.insert(parts, "%#DiagnosticError#E:" .. e)
	end
	if w > 0 then
		table.insert(parts, "%#DiagnosticWarn#W:" .. w)
	end
	if #parts == 0 then
		return ""
	end
	return " " .. table.concat(parts, " ") .. "%* |"
end

-- Titan sessions from titan.nvim: those that need you (⚑) or have news (●)
-- in the warning colour, those working (…) plain. Empty until this Neovim
-- has talked to titand (the first :Titan), and when the plugin isn't there.
local function titan()
	local t = package.loaded.titan
	local ok, c = pcall(function()
		return t.counts()
	end)
	if not ok then
		return ""
	end
	local waiting, parts = {}, {}
	if c.need > 0 then
		waiting[#waiting + 1] = "⚑ " .. c.need
	end
	if c.news > 0 then
		waiting[#waiting + 1] = "● " .. c.news
	end
	if #waiting > 0 then
		parts[#parts + 1] = "%#DiagnosticWarn#" .. table.concat(waiting, " · ") .. "%*"
	end
	if c.working > 0 then
		parts[#parts + 1] = "… " .. c.working
	end
	return #parts > 0 and (table.concat(parts, " · ") .. " | ") or ""
end

local function short_path(buf)
	local name = vim.api.nvim_buf_get_name(buf)
	if name == "" then return "[No Name]" end
	local parent = vim.fn.fnamemodify(name, ":p:h:t")
	local fname = vim.fn.fnamemodify(name, ":t")
	if parent == "" or parent == "." then return fname end
	return parent .. "/" .. fname
end

-- The window's folder (follows :bcd/:lcd/:tcd, so a Titan feed shows its
-- session's folder), with home as ~.
local function folder(win, buf)
	return (vim.fn.fnamemodify(cwd_of(win, buf), ":~"):gsub("%%", "%%%%"))
end

_G.statusline = function()
	local win, buf = drawn_win()
	-- The mode belongs to the current window only; others show a dash.
	local mode = win == vim.api.nvim_get_current_win() and (mode_names[vim.fn.mode()] or vim.fn.mode()) or "-"
	return " "
		.. mode
		.. " | "
		.. folder(win, buf)
		.. " |"
		.. git_branch(win, buf)
		.. " "
		.. short_path(buf)
		.. diagnostics(buf)
		.. " %= %S %= "
		.. titan()
		.. "%Y"
		.. " %02l/%02L "
end

-- Tab label: "parent/file", with a "+" when any window in the tab is modified.
_G.tabline = function()
	local parts = {}
	for i = 1, vim.fn.tabpagenr("$") do
		local win = vim.fn.tabpagewinnr(i)
		local buf = vim.fn.tabpagebuflist(i)[win]
		-- A tab whose window has no buffer yet (neorex keeps one tab page).
		if type(buf) ~= "number" then
			goto continue
		end
		local path = vim.fn.bufname(buf)
		local label
		if path == "" then
			label = vim.bo[buf].buftype == "" and "[No Name]" or vim.bo[buf].filetype
		else
			local fname = vim.fn.fnamemodify(path, ":t")
			local parent = vim.fn.fnamemodify(path, ":p:h:t")
			label = (parent == "" or vim.bo[buf].buftype ~= "") and fname or parent .. "/" .. fname
		end
		local mod = vim.bo[buf].modified and " +" or ""
		local hl = i == vim.fn.tabpagenr() and "%#TabLineSel#" or "%#TabLine#"
		parts[#parts + 1] = hl .. "%" .. i .. "T " .. label:gsub("%%", "%%%%") .. mod .. " "
		::continue::
	end
	return table.concat(parts) .. "%#TabLineFill#%T"
end

return {
	options = {
		tabline = "%!v:lua.tabline()",
		statusline = "%!v:lua.statusline()",
		statuscolumn = "%s%l%#NonText# ",
	},
}
