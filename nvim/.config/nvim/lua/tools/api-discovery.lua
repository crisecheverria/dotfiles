local module = {}

-- Everything after ` -- ` is passed through to ripgrep as extra args (both
-- fzf-lua and snacks.picker parse the search string that way), so test files
-- are excluded with an rg glob rather than by the pattern itself.
local rules = {
	Golang = {
		Function = [[^func +(?:\([a-zA-Z0-9_]+ +\*?[a-zA-Z0-9_]+(?:\[.+\])?\))? *[A-Z][a-zA-Z0-9_]* -- -g=!*test*]],
		Type = [[^type +[A-Z][a-zA-Z0-9_]+ -- -g=!*test*]],
	},
	Lua = {
		Function = [[(?:function [a-zA-Z0-9_]+\(|[a-zA-Z0-9_]+ = function\(|= def\()]],
	},
	Rust = {
		-- We don't filter by file extension because Rust API searches often target
		-- individual files, unlike Go, where the package system makes it
		-- more common to search the entire directory.
		Function_and_Macro = [[(^\s*pub (const )?(unsafe )?fn +[a-zA-Z0-9_#]+|^\s*macro_rules! [a-zA-Z0-9_#]+|^impl )]],
		Type = [[^\s*pub (?:struct|union|enum|trait|type) [a-zA-Z0-9_#]+]],
	},
}

local parse_programming_language = function(path)
	if path:match("%.go$") or path == "go.mod" then
		return "Golang"
	elseif path:match("%.lua$") then
		return "Lua"
	elseif path:match("%.rs$") or path:lower() == "cargo.toml" then
		return "Rust"
	end
	return nil
end

module.module_api_search = function()
	local path = vim.api.nvim_buf_get_name(0)
	-- Extra grep opts: default is the whole cwd; Rust/Lua narrow to the
	-- current file (snacks passes `dirs` straight to rg, which accepts a
	-- file path as well as a directory).
	local scope = {}

	local programming_language = nil
	if not path:match("^oil://.*") then
		programming_language = parse_programming_language(path)
	else
		local handle = vim.uv.fs_scandir(vim.uv.cwd())
		if handle then
			while true do
				local name, t = vim.uv.fs_scandir_next(handle)
				if not name then
					break
				end
				if t == "file" then
					programming_language = parse_programming_language(name)
					if programming_language then
						break
					end
				end
			end
		end
	end
	if programming_language == nil then
		Snacks.picker.grep()
		return
	end

	if not path:match("^oil://.*") and (programming_language == "Rust" or programming_language == "Lua") then
		scope.dirs = { path }
	end

	local items = {}
	for item in pairs(rules[programming_language]) do
		table.insert(items, item)
	end
	table.sort(items)
	table.insert(items, "Any")

	Snacks.picker.select(items, {
		prompt = string.format("Search Package (%s)", programming_language),
	}, function(selected)
		if selected == nil then
			return
		end
		if selected == "Any" then
			Snacks.picker.grep(scope)
			return
		end
		-- `live = false` fixes the rg pattern to the rule and lets typing
		-- fuzzy-filter the results, matching fzf-lua's `grep` (as opposed to
		-- `live_grep`, which re-runs rg on every keystroke).
		Snacks.picker.grep(vim.tbl_extend("error", scope, {
			search = rules[programming_language][selected],
			live = false,
			regex = true,
			title = string.format("%s %s", programming_language, selected:gsub("_", " ")),
		}))
	end)
end

return module
