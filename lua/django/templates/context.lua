--- Detect Django template path strings.
---
--- Python call sites are resolved with Treesitter. An unfinished call such as
--- `render(request, "blo` does not parse into a `call` node, so the line is
--- repaired (closing quote and brackets) before it is parsed. Template tags
--- are scanned line by line because the `htmldjango` parser is optional.
local M = {}

local ts = require("django.completions.core.ts_context")

--- Filetypes that may contain Django template tags
M.TEMPLATE_FILETYPES = {
	html = true,
	htmldjango = true,
	django = true,
	djangohtml = true,
	jinja = true,
	jinja2 = true,
}

--- Python call sites and the argument positions that hold a template name
local CALL_SITES = {
	render = { positional = { [2] = true } },
	render_to_string = { positional = { [1] = true } },
	get_template = { positional = { [1] = true } },
	select_template = { positional = { [1] = true } },
	TemplateResponse = { positional = { [2] = true } },
	SimpleTemplateResponse = { positional = { [2] = true } },
}

--- Keyword arguments that always name a template, whatever the call is
local TEMPLATE_KEYWORDS = {
	template = true,
	template_name = true,
	template_name_list = true,
}

--- Assignment targets that hold a template name
local TEMPLATE_ASSIGNMENTS = { "template_name$" }

--- Tags whose first quoted argument names a template
local TEMPLATE_TAGS = { extends = true, include = true }

--- Detection rules for Django template paths.
---
--- Other features (URL names) pass their own rules to the same scanner, so
--- the string/tag handling lives in one place.
M.TEMPLATE_RULES = {
	calls = CALL_SITES,
	keywords = TEMPLATE_KEYWORDS,
	assignments = TEMPLATE_ASSIGNMENTS,
	tags = TEMPLATE_TAGS,
}

local PAIRS = {
	["("] = ")",
	["["] = "]",
	["{"] = "}",
}

--- Detect a template string at a position
--- @param bufnr number
--- @param row number 0-indexed line
--- @param col number 0-indexed column
--- @param filetype string|nil Defaults to the buffer filetype
--- @param rules table|nil Defaults to M.TEMPLATE_RULES
--- @return table|nil
function M.detect(bufnr, row, col, filetype, rules)
	filetype = filetype or vim.bo[bufnr].filetype
	rules = rules or M.TEMPLATE_RULES

	if filetype == "python" then
		return M.python(bufnr, row, col, rules)
	end

	if M.TEMPLATE_FILETYPES[filetype] then
		return M.template(bufnr, row, col, rules)
	end

	return nil
end

--- Detect a template name inside a Python string argument
--- @param bufnr number
--- @param row number
--- @param col number
--- @param rules table|nil
--- @return table|nil
function M.python(bufnr, row, col, rules)
	rules = rules or M.TEMPLATE_RULES
	local line = ts.__line(bufnr, row)
	local before = line:sub(1, col)
	local state = M.__scan(before)
	local open = state.string

	if not open then
		return nil
	end

	-- f-strings interpolate expressions, so their content is not a literal
	if line:sub(open.start - 1, open.start - 1):lower() == "f" then
		return nil
	end

	local content_start = open.start + (open.triple and 3 or 1)
	local snippet = before .. open.quote:rep(open.triple and 3 or 1) .. state.closers
	local ok, root = pcall(M.__parse, snippet)
	if not ok or not root then
		return nil
	end

	local probe = math.max(0, col - 1)
	local node = root:named_descendant_for_range(0, probe, 0, probe)
	local string_node = node and ts.__ancestor(node, "string")
	if not string_node then
		return nil
	end

	local call = M.__python_site(string_node, snippet, rules)
	if not call then
		return nil
	end

	local close = M.__find_close(line, col + 1, open.quote, open.triple)

	return {
		kind = "python",
		call = call,
		prefix = line:sub(content_start, col),
		quote = open.quote,
		content_start = content_start - 1,
		content_end = close and (close - 1) or nil,
	}
end

--- Detect a template name inside a tag such as `{% extends %}` or `{% url %}`
--- @param bufnr number
--- @param row number
--- @param col number
--- @param rules table|nil
--- @return table|nil
function M.template(bufnr, row, col, rules)
	rules = rules or M.TEMPLATE_RULES
	local line = ts.__line(bufnr, row)
	local before = line:sub(1, col)

	local tag_start = nil
	local search = 1
	while true do
		local found = before:find("{%", search, true)
		if not found then
			break
		end
		tag_start = found
		search = found + 2
	end

	if not tag_start then
		return nil
	end

	-- A closed tag cannot hold the cursor
	if before:find("%}", tag_start, true) then
		return nil
	end

	local head = before:sub(tag_start + 2):match("^%-?%s*[%a_]+")
	local tag = head and head:match("[%a_]+$")
	if not tag or not rules.tags[tag] then
		return nil
	end

	local quote_pos = before:find("[\"']", tag_start + 2 + #head + 1)
	if not quote_pos then
		return nil
	end

	local quote = before:sub(quote_pos, quote_pos)
	local content = before:sub(quote_pos + 1)
	if content:find(quote, 1, true) then
		return nil
	end

	local close = M.__find_close(line, col + 1, quote, false)

	return {
		kind = "template",
		tag = tag,
		prefix = content,
		quote = quote,
		content_start = quote_pos,
		content_end = close and (close - 1) or nil,
	}
end

--- Complete template literal under the cursor.
---
--- Unlike detect(), which returns the prefix typed so far for completion, this
--- returns the whole literal together with its buffer range so navigation can
--- jump to the file. The whole buffer is parsed, so a template string on its
--- own line inside a multi-line Python call is found.
---
--- @class DjangoTemplateString
--- @field kind "python"|"template"
--- @field name string Literal content without quotes
--- @field call string|nil Owning call site, keyword or tag
--- @field start_row number 0-indexed content start
--- @field start_col number
--- @field end_row number 0-indexed content end (exclusive)
--- @field end_col number

--- Find a complete template literal at a position
--- @param bufnr number
--- @param row number 0-indexed line
--- @param col number 0-indexed column
--- @param filetype string|nil Defaults to the buffer filetype
--- @param rules table|nil Defaults to M.TEMPLATE_RULES
--- @return DjangoTemplateString|nil
function M.string_at(bufnr, row, col, filetype, rules)
	filetype = filetype or vim.bo[bufnr].filetype
	rules = rules or M.TEMPLATE_RULES

	if filetype == "python" then
		return M.__string_at_python(bufnr, row, col, rules)
	end

	if M.TEMPLATE_FILETYPES[filetype] then
		return M.__string_at_template(bufnr, row, col, rules)
	end

	return nil
end

--- Find the complete Python string literal under the cursor
--- @param bufnr number
--- @param row number
--- @param col number
--- @param rules table|nil
--- @return DjangoTemplateString|nil
function M.__string_at_python(bufnr, row, col, rules)
	local root = ts.__root(bufnr)
	if not root then
		return nil
	end

	local line = ts.__line(bufnr, row)
	local position = math.max(0, math.min(col, #line))
	local node = nil

	for _, probe in ipairs({ position, position - 1 }) do
		if probe >= 0 then
			local candidate = root:named_descendant_for_range(row, probe, row, probe)
			if candidate and candidate:type() ~= "module" then
				node = candidate
				break
			end
		end
	end

	local string_node = node and ts.__ancestor(node, "string")
	if not string_node then
		return nil
	end

	local first = string_node:named_child(0)
	local last = string_node:named_child(string_node:named_child_count() - 1)

	-- An unterminated literal cannot be resolved to a file
	if not first or first:type() ~= "string_start" or not last or last:type() ~= "string_end" then
		return nil
	end

	-- f-strings interpolate expressions, so their content is not a literal
	if vim.treesitter.get_node_text(first, bufnr):lower():find("f", 1, true) then
		return nil
	end

	local call = M.__python_site(string_node, bufnr, rules)
	if not call then
		return nil
	end

	local content = {}
	for child in string_node:iter_children() do
		if child:type() == "string_content" then
			table.insert(content, vim.treesitter.get_node_text(child, bufnr))
		end
	end

	local _, _, start_row, start_col = first:range()
	local end_row, end_col = last:range()

	return {
		kind = "python",
		name = table.concat(content),
		call = call,
		start_row = start_row,
		start_col = start_col,
		end_row = end_row,
		end_col = end_col,
	}
end

--- Find the complete template literal inside a tag such as `{% extends %}` or `{% url %}`
--- @param bufnr number
--- @param row number
--- @param col number
--- @param rules table|nil
--- @return DjangoTemplateString|nil
function M.__string_at_template(bufnr, row, col, rules)
	rules = rules or M.TEMPLATE_RULES
	local line = ts.__line(bufnr, row)
	local search = 1

	while true do
		local tag_start = line:find("{%", search, true)
		if not tag_start then
			return nil
		end

		local tag_end = line:find("%}", tag_start + 2, true)
		search = tag_start + 2

		-- The cursor has to sit somewhere inside the tag
		if tag_end and col >= tag_start - 1 and col < tag_end then
			local body_start = tag_start + 2
			local body = line:sub(body_start, tag_end - 1)
			local head_end = select(2, body:find("^%-?%s*[%a_]+"))
			local tag = head_end and body:sub(1, head_end):match("[%a_]+$")

			if tag and rules.tags[tag] then
				local literal = M.__tag_literal(line, body_start + head_end, tag_end - 1)
				if literal and col >= literal.quote_start and col <= literal.quote_end then
					return {
						kind = "template",
						name = literal.value,
						call = tag,
						start_row = row,
						start_col = literal.start_col,
						end_row = row,
						end_col = literal.end_col,
					}
				end
			end
		end
	end
end

--- Read the first quoted argument of a template tag
--- @param line string
--- @param from number 1-based index to start searching
--- @param limit number|nil 1-based index the literal must end before
--- @return table|nil { value, start_col, end_col, quote_start, quote_end }
function M.__tag_literal(line, from, limit)
	local quote_pos = line:find("[\"']", from)
	if not quote_pos or (limit and quote_pos > limit) then
		return nil
	end

	local quote = line:sub(quote_pos, quote_pos)
	local close = M.__find_close(line, quote_pos + 1, quote, false)
	if not close or (limit and close > limit) then
		return nil
	end

	return {
		value = line:sub(quote_pos + 1, close - 1),
		start_col = quote_pos,
		end_col = close - 1,
		quote_start = quote_pos - 1,
		quote_end = close - 1,
	}
end

--- Parse a one line Python snippet
--- @param source string
--- @return TSNode|nil
function M.__parse(source)
	local ok, parser = pcall(vim.treesitter.get_string_parser, source, "python")
	if not ok or not parser then
		return nil
	end

	local trees = parser:parse()
	if not trees or not trees[1] then
		return nil
	end

	return trees[1]:root()
end

--- Get the text of a node
--- @param node TSNode
--- @param source number|string Buffer number or source string
--- @return string
function M.__text(node, source)
	if not node then
		return ""
	end

	return vim.treesitter.get_node_text(node, source) or ""
end

--- Resolve which Python call site owns a string node
--- @param string_node TSNode
--- @param source string
--- @param rules table|nil
--- @return string|nil
function M.__python_site(string_node, source, rules)
	rules = rules or M.TEMPLATE_RULES
	local parent = string_node:parent()
	if not parent then
		return nil
	end

	local parent_type = parent:type()

	if parent_type == "keyword_argument" then
		local name_node = parent:field("name")[1]
		local name = name_node and M.__text(name_node, source) or nil
		if name and rules.keywords[name] then
			return name
		end
		return nil
	end

	if parent_type == "assignment" then
		local left = parent:field("left")[1]
		local name = left and M.__text(left, source) or nil
		if name and name:match("^[%w_%.]+$") and M.__matches_assignment(name, rules.assignments) then
			return name
		end
		return nil
	end

	local argument = parent
	if parent_type == "list" then
		argument = parent:parent()
	end

	if not argument or argument:type() ~= "argument_list" then
		return nil
	end

	local call = argument:parent()
	if not call or call:type() ~= "call" then
		return nil
	end

	local function_node = call:field("function")[1]
	local function_text = function_node and M.__text(function_node, source) or ""
	local call_name = function_text:match("([%w_]+)%s*$")
	local site = call_name and rules.calls[call_name]
	if not site then
		return nil
	end

	local target = parent_type == "list" and parent or string_node
	local index = M.__argument_index(argument, target)
	if site.positional[index] then
		return call_name
	end

	return nil
end

--- Whether an assignment target matches one of the rule patterns
--- @param name string
--- @param patterns string[]|nil
--- @return boolean
function M.__matches_assignment(name, patterns)
	for _, pattern in ipairs(patterns or {}) do
		if name:match(pattern) then
			return true
		end
	end

	return false
end

--- Position of a node inside an argument list (1-based)
--- @param argument_list TSNode
--- @param target TSNode
--- @return number
function M.__argument_index(argument_list, target)
	local target_start_row, target_start_col, target_end_row, target_end_col = target:range()
	local index = 0

	for child in argument_list:iter_children() do
		if child:named() then
			index = index + 1
			local start_row, start_col, end_row, end_col = child:range()
			if
				start_row == target_start_row
				and start_col == target_start_col
				and end_row == target_end_row
				and end_col == target_end_col
			then
				return index
			end
		end
	end

	return index
end

--- Scan code for an open string and unmatched brackets
--- @param text string
--- @return table { string = table|nil, closers = string }
function M.__scan(text)
	local index = 1
	local length = #text
	local open = nil
	local stack = {}

	while index <= length do
		local char = text:sub(index, index)

		if open then
			if char == "\\" then
				index = index + 2
			elseif open.triple and text:sub(index, index + 2) == open.quote:rep(3) then
				open = nil
				index = index + 3
			elseif not open.triple and char == open.quote then
				open = nil
				index = index + 1
			else
				index = index + 1
			end
		elseif char == "#" then
			break
		elseif char == '"' or char == "'" then
			if text:sub(index, index + 2) == char:rep(3) then
				open = { start = index, quote = char, triple = true }
				index = index + 3
			else
				open = { start = index, quote = char, triple = false }
				index = index + 1
			end
		elseif PAIRS[char] then
			table.insert(stack, char)
			index = index + 1
		elseif char == ")" or char == "]" or char == "}" then
			if #stack > 0 and PAIRS[stack[#stack]] == char then
				table.remove(stack)
			end
			index = index + 1
		else
			index = index + 1
		end
	end

	local closers = {}
	for stack_index = #stack, 1, -1 do
		table.insert(closers, PAIRS[stack[stack_index]])
	end

	return { string = open, closers = table.concat(closers) }
end

--- Find the closing quote of a string (1-based index)
--- @param line string
--- @param from number First character to inspect (1-based)
--- @param quote string
--- @param triple boolean
--- @return number|nil
function M.__find_close(line, from, quote, triple)
	local index = from
	local length = #line

	while index <= length do
		local char = line:sub(index, index)

		if char == "\\" then
			index = index + 2
		elseif triple and line:sub(index, index + 2) == quote:rep(3) then
			return index
		elseif not triple and char == quote then
			return index
		else
			index = index + 1
		end
	end

	return nil
end

return M
