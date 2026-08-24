-- Snippets available in every filetype (lua/plugins.lua lazy-loads this
-- directory via luasnip.loaders.from_lua). Add more <ft>.lua files here for
-- filetype-specific snippets, e.g. lua.lua, python.lua.

return {
	s("date", f(function()
		return os.date("%Y-%m-%d")
	end)),
	s("todo", fmt("TODO({}): {}", { i(1, "name"), i(0) })),
}
