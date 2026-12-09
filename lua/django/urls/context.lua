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

--- Callees that declare a route in a urlconf
local DECLARATION_CALLEES = { path = true, re_path = true, url = true }

--- Find `path(`/`re_path(`/`url(` call starts on a line
--- @param text string
--- @return table[] { col } 1-indexed column of the opening paren
local function call_starts(text)
	local starts = {}
	local position = 1

	while position <= #text do
		local first, last, callee = text:find("([%a_][%w_%.]*)%s*%(", position)
		if not first then
			break
		end

		local tail = callee:match("([^%.]+)$")
		if tail and DECLARATION_CALLEES[tail] then
			starts[#starts + 1] = { col = last }
		end
		position = last + 1
	end

	return starts
end

--- Scan from a call's opening paren to a position, skipping quoted strings
--- Returns the depth at the target, or 0 with the closing position when the
--- call closes at or before the target.
--- @param lines string[]
--- @param start_line number 0-indexed
--- @param start_col number 1-indexed column of `(`
--- @param end_line number 0-indexed
--- @param end_col number 0-indexed column bound (exclusive-ish)
--- @return number depth
--- @return number|nil close_line
--- @return number|nil close_col
local function depth_at(lines, start_line, start_col, end_line, end_col)
	local depth = 0
	local quote = nil

	for line = start_line, end_line do
		local text = lines[line + 1] or ""
		local from = line == start_line and start_col or 1
		local upto = line == end_line and math.min(end_col, #text) or #text
		local index = from

		while index <= upto do
			local char = text:sub(index, index)
			if quote then
				if char == "\\" then
					index = index + 1
				elseif char == quote then
					quote = nil
				end
			elseif char == '"' or char == "'" then
				quote = char
			elseif char == "(" then
				depth = depth + 1
			elseif char == ")" then
				depth = depth - 1
				if depth == 0 then
					return 0, line, index
				end
			end
			index = index + 1
		end
	end

	return depth, nil, nil
end

--- Find the `path()`/`re_path()` declaration enclosing a position
--- Lets navigation work from inside a urlconf, where the string under the
--- cursor is a pattern rather than a reverse name.
--- @param bufnr number
--- @param row number 0-indexed line
--- @param col number 0-indexed column
--- @param filetype string|nil Defaults to the buffer filetype
--- @return table|nil { name, line, end_line } lines are 1-indexed
function M.declaration_at(bufnr, row, col, filetype)
	filetype = filetype or vim.bo[bufnr].filetype
	if filetype ~= "python" then
		return nil
	end

	local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
	local best = nil

	for line = 0, row do
		for _, start in ipairs(call_starts(lines[line + 1] or "")) do
			if line == row and start.col - 1 > col then
				break
			end

			local depth = depth_at(lines, line, start.col, row, col + 1)
			if depth > 0 then
				best = { line = line, col = start.col }
			end
		end
	end

	if not best then
		return nil
	end

	local last_line = math.min(#lines - 1, best.line + 40)
	local _, close_line = depth_at(lines, best.line, best.col, last_line, math.max(#(lines[last_line + 1] or ""), col + 1))
	local end_line = close_line or last_line

	local text = table.concat(vim.list_slice(lines, best.line + 1, end_line + 1), "\n")
	local name = text:match('name%s*=%s*"([^"]+)"') or text:match("name%s*=%s*'([^']+)'")

	return { name = name, line = best.line + 1, end_line = end_line + 1 }
end

return M
