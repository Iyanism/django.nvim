--- Detect URL names inside Python reverse()/redirect() calls and {% url %} tags.
---
--- The string and tag scanning is shared with template path detection; only
--- the call-site, keyword and tag tables differ.
local M = {}

local template_context = require("django.templates.context")

--- Python call sites and the argument positions that hold a URL name
M.RULES = {
	calls = {
		reverse = { positional = { [1] = true } },
		reverse_lazy = { positional = { [1] = true } },
		redirect = { positional = { [1] = true } },
	},
	keywords = { viewname = true },
	assignments = {},
	tags = { url = true },
}

--- Detect a URL name at a position
--- @param bufnr number
--- @param row number 0-indexed line
--- @param col number 0-indexed column
--- @param filetype string|nil Defaults to the buffer filetype
--- @return table|nil
function M.detect(bufnr, row, col, filetype)
	return template_context.detect(bufnr, row, col, filetype, M.RULES)
end

--- Find a complete URL name literal at a position
--- @param bufnr number
--- @param row number 0-indexed line
--- @param col number 0-indexed column
--- @param filetype string|nil Defaults to the buffer filetype
--- @return table|nil
function M.string_at(bufnr, row, col, filetype)
	return template_context.string_at(bufnr, row, col, filetype, M.RULES)
end

return M
