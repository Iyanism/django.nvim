--- Completion items for Django URL names.
local M = {}

local completion_builder = require("django.completions.core.completion_builder")

--- Build completion items for the typed URL name prefix
--- @param prefix string Raw text between the quote and the cursor
--- @param data UrlData
--- @param opts table|nil { include_third_party, row, content_start, content_end, col }
--- @return table[]
function M.build(prefix, data, opts)
	opts = opts or {}
	local normalized = M.normalize(prefix)
	local items = {}

	for _, name in ipairs(data.names) do
		local url = data.by_name[name]
		if url and (url.in_project or opts.include_third_party) and M.matches(url, normalized) then
			table.insert(items, M.__item(url, opts))
		end
	end

	table.sort(items, function(left, right)
		return left.sortText < right.sortText
	end)

	return items
end

--- Strip whitespace the user may have typed before the name
--- @param prefix string|nil
--- @return string
function M.normalize(prefix)
	return vim.trim(prefix or "")
end

--- Whether a URL name matches the typed prefix
--- `blog:po` matches the qualified name; bare `post` matches the short name
--- or one of its dash/underscore separated segments.
--- @param url UrlInfo
--- @param prefix string
--- @return boolean
function M.matches(url, prefix)
	if prefix == "" then
		return true
	end

	if url.name:sub(1, #prefix) == prefix then
		return true
	end

	if prefix:find(":", 1, true) then
		return false
	end

	if url.short_name:sub(1, #prefix) == prefix then
		return true
	end

	for segment in url.short_name:gmatch("[^-_]+") do
		if segment:sub(1, #prefix) == prefix then
			return true
		end
	end

	return false
end

--- Build a single completion item
--- @param url UrlInfo
--- @param opts table
--- @return table
function M.__item(url, opts)
	local name = url.name
	local namespace = url.namespace ~= "" and url.namespace or "root"

	local item = {
		label = name,
		filterText = name,
		insertText = name,
		detail = completion_builder.provenance("url", "url · " .. namespace),
		documentation = { kind = "markdown", value = M.__documentation(url) },
		kind_name = completion_builder.KIND_NAME,
		kind_icon = completion_builder.KIND_ICON,
		kind_hl = completion_builder.KIND_HL,
		sortText = (url.in_project and "0" or "1") .. name,
	}

	if opts.row ~= nil and opts.content_start ~= nil and opts.col ~= nil then
		item.textEdit = {
			newText = name,
			range = {
				start = { line = opts.row, character = opts.content_start },
				["end"] = { line = opts.row, character = opts.content_end or opts.col },
			},
		}
	end

	return item
end

--- Markdown documentation for a URL name
--- @param url UrlInfo
--- @return string
function M.__documentation(url)
	local lines = {
		"URL `" .. url.name .. "`",
		"",
		"- pattern: `" .. url.pattern .. "`",
		"- view: `" .. url.view .. "`",
	}

	if url.file then
		local location = url.file
		if url.line then
			location = string.format("%s:%d", url.file, url.line)
		end
		table.insert(lines, "- file: `" .. location .. "`")
	end

	if #url.params > 0 then
		table.insert(lines, "- params: `" .. table.concat(url.params, "`, `") .. "`")
	end

	if #url.methods > 0 then
		table.insert(lines, "- methods: " .. table.concat(url.methods, ", "))
	end

	table.insert(lines, "")
	table.insert(lines, "```django")
	table.insert(lines, M.__template_example(url))
	table.insert(lines, "```")
	table.insert(lines, "")
	table.insert(lines, "```python")
	table.insert(lines, M.__python_example(url))
	table.insert(lines, "```")

	return table.concat(lines, "\n")
end

--- `{% url %}` example, including path parameters
--- @param url UrlInfo
--- @return string
function M.__template_example(url)
	local args = #url.params > 0 and (" " .. table.concat(url.params, " ")) or ""
	return string.format('{%% url "%s"%s %%}', url.name, args)
end

--- `reverse()` example, including path parameters
--- @param url UrlInfo
--- @return string
function M.__python_example(url)
	local args = #url.params > 0 and (", args=[" .. table.concat(url.params, ", ") .. "]") or ""
	return string.format('reverse("%s"%s)', url.name, args)
end

return M
