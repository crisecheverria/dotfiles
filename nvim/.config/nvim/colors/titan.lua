-- Titan's colours for Neovim, light and dark in one scheme: "Titan Paper" when
-- 'background' is light, "Titan Console" when it is dark. The scheme never sets
-- 'background' itself; init.lua sets it from the Mac's appearance and loads the
-- scheme again when it changes, so Neovim follows the system's day/night switch.
--
-- Written by hand (2026-12-07) from what Titan generated for each theme. Swift
-- Titan's nvim-colorscheme = true would overwrite this file with one mode only,
-- so leave that setting off.
vim.cmd("highlight clear")
if vim.fn.exists("syntax_on") == 1 then
	vim.cmd("syntax reset")
end
vim.g.colors_name = "titan"

-- a mixed toward b by t (0..1), as "#rrggbb".
local function mix(a, b, t)
	local out = "#"
	for i = 2, 6, 2 do
		local x = tonumber(a:sub(i, i + 1), 16)
		local y = tonumber(b:sub(i, i + 1), 16)
		out = out .. string.format("%02x", math.floor(x + (y - x) * t + 0.5))
	end
	return out
end

-- Each theme: its Ghostty palette (0..15), then the roles the highlights use.
local function roles(t)
	t.panel = t.panel or mix(t.bg, t.fg, 0.06)
	t.raised = t.raised or mix(t.bg, t.fg, 0.12)
	t.dim = t.dim or mix(t.bg, t.fg, 0.35)
	t.muted = t.muted or mix(t.bg, t.fg, 0.55)
	t.diff_add = t.diff_add or mix(t.bg, t.p[2], 0.18)
	t.diff_change = t.diff_change or mix(t.bg, t.p[4], 0.15)
	t.diff_delete = t.diff_delete or mix(t.bg, t.p[1], 0.15)
	t.diff_text = t.diff_text or mix(t.bg, t.p[4], 0.30)
	return t
end

local themes = {
	-- Titan Console, exactly as Titan generated it.
	dark = roles({
		bg = "#0a0d13",
		fg = "#e8ecf3",
		cursor = "#7ee08a",
		sel = "#26324a",
		panel = "#171a20",
		raised = "#25282e",
		dim = "#585b61",
		muted = "#84888e",
		diff_add = "#1f3328",
		diff_change = "#1b2135",
		diff_delete = "#2d1e21",
		diff_text = "#2c3557",
		p = {
			[0] = "#2a3344", "#f0806e", "#7ee08a", "#f0a840", "#7b93f5", "#a98bf0", "#5fc8d8", "#c9d0dc",
			"#7c869a", "#ff9d8c", "#a2efac", "#f7c373", "#a3b5ff", "#c4aeff", "#8fdfeb", "#f4f7fb",
		},
	}),
	-- Titan Paper (resources/themes/Titan Paper in titan-gpui), same mapping.
	light = roles({
		bg = "#f3f1ec",
		fg = "#1f1e1c",
		cursor = "#e2664b",
		sel = "#dad6cd",
		p = {
			[0] = "#d9d7d2", "#c23b3b", "#445941", "#6f4a03", "#3a4fd1", "#8a389c", "#1e5780", "#6d6c69",
			"#878683", "#912727", "#5b7457", "#906102", "#3245ac", "#733282", "#3071a1", "#3b3a38",
		},
	}),
}

local c = themes[vim.o.background == "light" and "light" or "dark"]
local p = c.p

local hl = function(group, spec)
	vim.api.nvim_set_hl(0, group, spec)
end
hl("Normal", { fg = c.fg, bg = c.bg })
hl("NormalNC", { fg = c.fg, bg = c.bg })
hl("NormalFloat", { fg = c.fg, bg = c.panel })
hl("FloatBorder", { fg = c.dim, bg = c.panel })
hl("Cursor", { fg = c.bg, bg = c.cursor })
hl("CursorLine", { bg = c.panel })
hl("CursorColumn", { bg = c.panel })
hl("ColorColumn", { bg = c.panel })
hl("LineNr", { fg = c.dim })
hl("CursorLineNr", { fg = c.fg, bold = true })
hl("SignColumn", { bg = "NONE" })
hl("Visual", { bg = c.sel })
hl("Search", { fg = c.bg, bg = p[3] })
hl("IncSearch", { fg = c.bg, bg = p[11] })
hl("CurSearch", { fg = c.bg, bg = p[11] })
hl("MatchParen", { fg = p[11], bold = true })
hl("StatusLine", { fg = c.fg, bg = c.raised })
hl("StatusLineNC", { fg = c.muted, bg = c.panel })
hl("WinSeparator", { fg = c.raised })
hl("VertSplit", { fg = c.raised })
hl("TabLine", { fg = c.muted, bg = c.panel })
hl("TabLineSel", { fg = c.fg, bg = c.bg, bold = true })
hl("TabLineFill", { bg = c.panel })
hl("Pmenu", { fg = c.fg, bg = c.raised })
hl("PmenuSel", { fg = c.fg, bg = c.sel })
hl("PmenuSbar", { bg = c.panel })
hl("PmenuThumb", { bg = c.dim })
hl("Folded", { fg = c.muted, bg = c.panel })
hl("NonText", { fg = c.dim })
hl("Whitespace", { fg = c.dim })
hl("EndOfBuffer", { fg = c.bg })
hl("Directory", { fg = p[4] })
hl("Title", { fg = p[4], bold = true })
hl("Comment", { fg = p[8], italic = true })
hl("Constant", { fg = p[6] })
hl("String", { fg = p[2] })
hl("Character", { fg = p[2] })
hl("Number", { fg = p[3] })
hl("Boolean", { fg = p[3] })
hl("Float", { fg = p[3] })
hl("Identifier", { fg = c.fg })
hl("Function", { fg = p[4] })
hl("Statement", { fg = p[5] })
hl("Keyword", { fg = p[5] })
hl("Conditional", { fg = p[5] })
hl("Repeat", { fg = p[5] })
hl("Operator", { fg = c.muted })
hl("PreProc", { fg = p[13] })
hl("Type", { fg = p[11] })
hl("Special", { fg = p[14] })
hl("Delimiter", { fg = c.muted })
hl("Todo", { fg = c.bg, bg = p[3], bold = true })
hl("Error", { fg = p[1] })
hl("ErrorMsg", { fg = p[1] })
hl("WarningMsg", { fg = p[3] })
hl("MoreMsg", { fg = p[2] })
hl("Question", { fg = p[4] })
hl("DiffAdd", { bg = c.diff_add })
hl("DiffChange", { bg = c.diff_change })
hl("DiffDelete", { fg = p[1], bg = c.diff_delete })
hl("DiffText", { bg = c.diff_text })
hl("Added", { fg = p[2] })
hl("Changed", { fg = p[4] })
hl("Removed", { fg = p[1] })
hl("DiagnosticError", { fg = p[1] })
hl("DiagnosticWarn", { fg = p[3] })
hl("DiagnosticInfo", { fg = p[4] })
hl("DiagnosticHint", { fg = p[6] })
hl("DiagnosticOk", { fg = p[2] })
hl("DiagnosticUnderlineError", { undercurl = true, sp = p[1] })
hl("DiagnosticUnderlineWarn", { undercurl = true, sp = p[3] })
hl("DiagnosticUnderlineInfo", { undercurl = true, sp = p[4] })
hl("DiagnosticUnderlineHint", { undercurl = true, sp = p[6] })
hl("SpellBad", { undercurl = true, sp = p[1] })

for i = 0, 15 do
	vim.g["terminal_color_" .. i] = p[i]
end
