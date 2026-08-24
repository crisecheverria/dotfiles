-- Markdown-specific snippets, lazy-loaded on the first markdown buffer.

return {
	s("img", fmt("![{}]({})", { i(1, "alt text"), i(0, "path/to/image.png") })),
	s("link", fmt("[{}]({})", { i(1, "text"), i(0, "url") })),
	s(
		"code",
		fmt(
			[[
```{}
{}
```]],
			{ i(1, "lang"), i(0) }
		)
	),
	s(
		"table",
		fmt(
			[[
| {} | {} |
| --- | --- |
| {} | {} |]],
			{ i(1, "Header"), i(2, "Header"), i(3), i(0) }
		)
	),
}
