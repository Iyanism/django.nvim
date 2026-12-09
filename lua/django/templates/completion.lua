--- Completion items for Django template paths.
local M = {}

local completion_builder = require("django.completions.core.completion_builder")

--- Build completion items for the typed template path prefix
--- @param prefix string Raw text between the quote and the cursor
--- @param data TemplateData
--- @param opts table|nil { include_third_party, row, content_start, content_end, col }
--- @return table[]
function M.build(prefix, data, opts)
	opts = opts or {}
	local normalized = M.normalize(prefix)
	local items = {}

	for _, name in ipairs(data.names) do
		local template = data.by_name[name]
		if template and (template.in_project or opts.include_third_party) and M.matches(name, normalized) then
			table.insert(items, M.__item(template, opts))
		end
	end

	table.sort(items, function(left, right)
		return left.sortText < right.sortText
	end)

	return items
end

--- Strip path noise the user may have typed before the template name
--- @param prefix string|nil
--- @return string
function M.normalize(prefix)
	local normalized = prefix or ""
	normalized = normalized:gsub("^%./", "")
	normalized = normalized:gsub("^/", "")
	return normalized
end

--- Whether a template name matches the typed prefix
--- Without a slash the prefix may match any path segment, so `post` finds
--- `blog/post_list.html`.
--- @param name string
--- @param prefix string
--- @return boolean
function M.matches(name, prefix)
	if prefix == "" then
		return true
	end

	if name:sub(1, #prefix) == prefix then
		return true
	end

	if not prefix:find("/", 1, true) then
		for segment in name:gmatch("[^/]+") do
			if segment:sub(1, #prefix) == prefix then
				return true
			end
		end
	end

	return false
end

--- Build a single completion item
--- @param template TemplateInfo
--- @param opts table
--- @return table
function M.__item(template, opts)
	local name = template.name
	local detail = "template · project"
	if template.app then
		detail = "template · " .. template.app
	end

	local item = {
		label = name,
		filterText = name,
		insertText = name,
		detail = completion_builder.provenance("template", detail),
		documentation = { kind = "markdown", value = M.__documentation(template) },
		kind_name = completion_builder.KIND_NAME,
		kind_icon = completion_builder.KIND_ICON,
		kind_hl = completion_builder.KIND_HL,
		sortText = (template.in_project and "0" or "1") .. name,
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

--- Markdown documentation for a template
--- @param template TemplateInfo
--- @return string
function M.__documentation(template)
	local lines = {
		"Template `" .. template.name .. "`",
		"",
		"- app: " .. (template.app and ("`" .. template.app .. "`") or "project"),
		"- source: " .. template.source,
		"- file: `" .. template.file .. "`",
		"",
		"```django",
		'{% include "' .. template.name .. '" %}',
		"```",
	}

	return table.concat(lines, "\n")
end

return M
