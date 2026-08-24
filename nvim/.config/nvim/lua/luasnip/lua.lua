-- Lua-specific snippets, lazy-loaded on the first Lua buffer.

return {
	s("req", fmt('local {} = require("{}")', { i(1, "name"), i(2, "module") })),
	s(
		"lf",
		fmt(
			[[
local function {}({})
	{}
end]],
			{ i(1, "name"), i(2), i(0) }
		)
	),
}
