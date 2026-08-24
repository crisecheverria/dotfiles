-- TSX-specific snippets, lazy-loaded on the first typescriptreact buffer.

return {
	s(
		"rfc",
		fmt(
			[[
export function {}() {{
	return (
		{}
	);
}}
]],
			{ i(1, "Component"), i(0, "<div></div>") }
		)
	),
	s("us", fmt("const [{}, {}] = useState({});", { i(1, "state"), i(2, "setState"), i(0) })),
	s(
		"ue",
		fmt(
			[[
useEffect(() => {{
	{}
}}, [{}]);]],
			{ i(1), i(2) }
		)
	),
}
