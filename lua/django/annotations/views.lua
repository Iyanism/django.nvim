local M = {}

local config = require("django.config")
local fetcher = require("django.fetcher")
local utils = require("django.utils")

local SCRIPT_NAME = "get_views.py"
local CACHE_NAME = "DjangoViews"
local NAMESPACE = vim.api.nvim_create_namespace("DjangoViewAnnotations")

--- Canonical order for the methods in a hint
local METHOD_ORDER = { GET = 1, POST = 2, PUT = 3, PATCH = 4, DELETE = 5, HEAD = 6, OPTIONS = 7 }
local UNKNOWN_METHOD_RANK = 8

function M.setup()
	local augroup = vim.api.nvim_create_augroup("DjangoViewAnnotations", { clear = true })

	vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter" }, {
		group = augroup,
		pattern = "*.py",
		callback = function(args)
			M.render(args.buf)
		end,
	})

	vim.api.nvim_create_autocmd("User", {
		group = augroup,
		pattern = "DjangoDataRefreshed",
		callback = function(ev)
			if ev.data and ev.data.cache_name == CACHE_NAME then
				M.render_visible_buffers()
			end
		end,
	})

	vim.schedule(function()
		M.render_visible_buffers()
	end)
end

function M.clear(bufnr)
	if vim.api.nvim_buf_is_valid(bufnr) then
		vim.api.nvim_buf_clear_namespace(bufnr, NAMESPACE, 0, -1)
	end
end

function M.render_visible_buffers()
	local seen = {}

	for _, win in ipairs(vim.api.nvim_list_wins()) do
		local bufnr = vim.api.nvim_win_get_buf(win)
		if not seen[bufnr] then
			seen[bufnr] = true
			M.render(bufnr)
		end
	end
end

function M.render(bufnr)
	if not M.__should_render(bufnr) or not M.__enabled() then
		M.clear(bufnr)
		return
	end

	local data = fetcher.get_cached_data(CACHE_NAME)
	if not data or vim.tbl_isempty(data) then
		M.clear(bufnr)
		if utils.is_django_project() then
			fetcher.refresh_with_callback(SCRIPT_NAME, CACHE_NAME, { silent = true })
		end
		return
	end

	local file_path = M.__normalize_path(vim.api.nvim_buf_get_name(bufnr))
	local definitions = M.__find_definitions(bufnr)
	if vim.tbl_isempty(definitions.classes) and vim.tbl_isempty(definitions.functions) then
		M.clear(bufnr)
		return
	end

	local annotations = M.__collect_annotations(data, file_path, definitions)

	M.clear(bufnr)
	M.__render_pattern_annotations(bufnr, annotations.classes)
	M.__render_pattern_annotations(bufnr, annotations.functions)
	M.__render_method_annotations(bufnr, annotations.methods, annotations.method_names)
end

--- Enable, disable or toggle the view hints for the current session
--- @param state string|nil "enable", "disable" or nil to flip the current state
--- @return boolean enabled
function M.toggle(state)
	config.current.annotations = config.current.annotations or {}
	config.current.annotations.views = config.current.annotations.views or {}

	local enabled
	if state == "enable" then
		enabled = true
	elseif state == "disable" then
		enabled = false
	else
		enabled = not M.__enabled()
	end

	config.current.annotations.views.enabled = enabled
	M.render_visible_buffers()

	return enabled
end

--- Whether route hints are enabled
--- @return boolean
function M.__enabled()
	local annotations = config.current.annotations or {}
	local views = annotations.views or {}
	return views.enabled ~= false
end

--- Whether hints include reverse URL names
--- @return boolean
function M.__show_names()
	local annotations = config.current.annotations or {}
	local views = annotations.views or {}
	return views.show_names == true
end

function M.__should_render(bufnr)
	if not vim.api.nvim_buf_is_valid(bufnr) or not vim.api.nvim_buf_is_loaded(bufnr) then
		return false
	end

	if vim.bo[bufnr].buftype ~= "" then
		return false
	end

	if vim.bo[bufnr].filetype ~= "python" then
		return false
	end

	local file_path = vim.api.nvim_buf_get_name(bufnr)
	return file_path ~= ""
end

function M.__normalize_path(path)
	if not path or path == "" then
		return ""
	end

	return vim.fs.normalize(vim.fn.fnamemodify(path, ":p"))
end

--- Map the classes and functions defined in a buffer to their line numbers
--- @param bufnr number
--- @return table { classes = table<string, number>, functions = table<string, number> }
function M.__find_definitions(bufnr)
	local definitions = { classes = {}, functions = {} }
	local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

	for line_number, line in ipairs(lines) do
		local class_name = line:match("^%s*class%s+([%a_][%w_]*)%s*[%(:]")
		if class_name then
			definitions.classes[class_name] = line_number
		else
			local function_name = line:match("^%s*def%s+([%a_][%w_]*)%s*%(")
			if function_name then
				definitions.functions[function_name] = line_number
			end
		end
	end

	return definitions
end

--- Collect the annotations for the definitions that live in this buffer
--- @param data table[] DjangoViews endpoints
--- @param file_path string Normalized buffer path
--- @param definitions table
--- @return table { classes = table, functions = table, methods = table, method_names = table }
function M.__collect_annotations(data, file_path, definitions)
	local class_patterns = {}
	local function_patterns = {}
	local class_names = {}
	local function_names = {}
	local method_annotations = {}
	local method_names = {}
	local seen_methods = {}
	local path_cache = {}

	for _, item in ipairs(data) do
		local view_name = item.view_name
		local pattern = M.__normalize_pattern(item.pattern)
		local class_line = view_name and definitions.classes[view_name] or nil
		local function_line = view_name and definitions.functions[view_name] or nil

		if pattern and (class_line or function_line) and M.__item_path(item, path_cache) == file_path then
			if class_line then
				class_patterns[view_name] = class_patterns[view_name] or {}
				class_patterns[view_name][pattern] = true
				M.__add_name(class_names, view_name, item.qualified_name)

				if item.method and item.line and item.line > 0 and item.line ~= class_line then
					M.__add_method_annotation(method_annotations, seen_methods, item.line, item.method, pattern)
					M.__add_name(method_names, item.line, item.qualified_name)
				end
			elseif item.method and item.method ~= "" then
				M.__add_method_annotation(method_annotations, seen_methods, function_line, item.method, pattern)
				M.__add_name(method_names, function_line, item.qualified_name)
			else
				function_patterns[view_name] = function_patterns[view_name] or {}
				function_patterns[view_name][pattern] = true
				M.__add_name(function_names, view_name, item.qualified_name)
			end
		end
	end

	return {
		classes = M.__build_pattern_annotations(class_patterns, class_names, definitions.classes),
		functions = M.__build_pattern_annotations(function_patterns, function_names, definitions.functions),
		methods = method_annotations,
		method_names = method_names,
	}
end

--- Collapse the patterns of every definition into a root pattern and a count
--- @param patterns_by_name table<string, table<string, boolean>>
--- @param names_by_name table<string, table<string, boolean>>
--- @param lines_by_name table<string, number>
--- @return table<number, table>
function M.__build_pattern_annotations(patterns_by_name, names_by_name, lines_by_name)
	local annotations = {}

	for name, patterns in pairs(patterns_by_name) do
		local line_number = lines_by_name[name]
		local list = vim.tbl_keys(patterns)
		local root = M.__pick_root_pattern(list)

		if line_number and root then
			local names = vim.tbl_keys(names_by_name[name] or {})
			table.sort(names)
			annotations[line_number] = { root = root, count = #list, names = names }
		end
	end

	return annotations
end

--- Track the reverse names that resolve to a definition or method line
--- @param names_by_key table
--- @param key string|number
--- @param name string|nil
function M.__add_name(names_by_key, key, name)
	if not name or name == "" then
		return
	end

	names_by_key[key] = names_by_key[key] or {}
	names_by_key[key][name] = true
end

--- Register a method hint once per line, method and pattern
--- @param annotations table<number, table[]>
--- @param seen table<number, table<string, boolean>>
--- @param line_number number
--- @param method string
--- @param pattern string
function M.__add_method_annotation(annotations, seen, line_number, method, pattern)
	local method_name = string.upper(method)
	local key = method_name .. "|" .. pattern

	annotations[line_number] = annotations[line_number] or {}
	seen[line_number] = seen[line_number] or {}

	if not seen[line_number][key] then
		seen[line_number][key] = true
		table.insert(annotations[line_number], { method = method_name, pattern = pattern })
	end
end

--- Normalize an endpoint file once per render
--- @param item table
--- @param cache table<string, string>
--- @return string|nil
function M.__item_path(item, cache)
	if not item.file then
		return nil
	end

	if cache[item.file] == nil then
		cache[item.file] = M.__normalize_path(item.file)
	end

	return cache[item.file]
end

function M.__normalize_pattern(pattern)
	if not pattern or pattern == "" then
		return nil
	end

	if pattern:find("(?P<format>", 1, true) then
		return nil
	end

	local normalized = pattern
	normalized = normalized:gsub("%(%?P<([%w_]+)>[^%)]*%)", "<%1>")
	normalized = normalized:gsub("<[%w_]+:([%w_]+)>", "<%1>")
	normalized = normalized:gsub("%^", "")
	normalized = normalized:gsub("%$", "")
	normalized = normalized:gsub("//+", "/")

	if normalized:sub(1, 1) ~= "/" then
		normalized = "/" .. normalized
	end

	return normalized
end

function M.__pick_root_pattern(patterns)
	if not patterns or vim.tbl_isempty(patterns) then
		return nil
	end

	if #patterns == 1 then
		return patterns[1]
	end

	local split_patterns = {}
	local min_segment_count = nil

	for _, pattern in ipairs(patterns) do
		local segments = M.__split_pattern_segments(pattern)
		table.insert(split_patterns, segments)
		if not min_segment_count or #segments < min_segment_count then
			min_segment_count = #segments
		end
	end

	local common_segments = {}
	for index = 1, min_segment_count or 0 do
		local segment = split_patterns[1][index]
		if not segment then
			break
		end

		for pattern_index = 2, #split_patterns do
			if split_patterns[pattern_index][index] ~= segment then
				return M.__build_root_pattern(common_segments, patterns)
			end
		end

		table.insert(common_segments, segment)
	end

	return M.__build_root_pattern(common_segments, patterns)
end

function M.__split_pattern_segments(pattern)
	local segments = {}

	for segment in pattern:gmatch("[^/]+") do
		table.insert(segments, segment)
	end

	return segments
end

function M.__build_root_pattern(common_segments, patterns)
	if common_segments and not vim.tbl_isempty(common_segments) then
		return "/" .. table.concat(common_segments, "/") .. "/"
	end

	table.sort(patterns, function(left, right)
		if #left == #right then
			return left < right
		end
		return #left < #right
	end)

	return patterns[1]
end

--- Render the root pattern of classes and functions below their definition
--- @param bufnr number
--- @param annotations table<number, table>
function M.__render_pattern_annotations(bufnr, annotations)
	local line_count = vim.api.nvim_buf_line_count(bufnr)
	local line_numbers = vim.tbl_keys(annotations)
	table.sort(line_numbers)

	for _, line_number in ipairs(line_numbers) do
		if line_number >= 1 and line_number <= line_count then
			local annotation_line = M.__find_signature_end_line(bufnr, line_number)
			local indent = M.__get_line_indent(bufnr, line_number)
			vim.api.nvim_buf_set_extmark(bufnr, NAMESPACE, annotation_line - 1, 0, {
				virt_lines = {
					{
						{ indent .. "# " .. M.__pattern_text(annotations[line_number]), "Comment" },
					},
				},
			})
		end
	end
end

--- Hint text for a definition: the root pattern, route count and names
--- @param annotation table { root = string, count = number, names = string[] }
--- @return string
function M.__pattern_text(annotation)
	local text = annotation.root

	if annotation.count and annotation.count > 1 then
		text = string.format("%s (%d routes)", text, annotation.count)
	end

	local suffix = M.__name_suffix(annotation.names)
	if suffix then
		text = text .. " · " .. suffix
	end

	return text
end

--- Reverse name suffix for a hint when `annotations.views.show_names` is on
--- @param names string[]|nil
--- @return string|nil
function M.__name_suffix(names)
	if not M.__show_names() or not names or #names == 0 then
		return nil
	end

	if #names == 1 then
		return names[1]
	end

	return string.format("%d names", #names)
end

function M.__render_method_annotations(bufnr, method_annotations, method_names)
	local line_count = vim.api.nvim_buf_line_count(bufnr)
	local line_numbers = vim.tbl_keys(method_annotations)
	table.sort(line_numbers)

	for _, line_number in ipairs(line_numbers) do
		local items = method_annotations[line_number]
		local names = vim.tbl_keys((method_names or {})[line_number] or {})
		table.sort(names)
		table.sort(items, function(left, right)
			local left_rank = METHOD_ORDER[left.method] or UNKNOWN_METHOD_RANK
			local right_rank = METHOD_ORDER[right.method] or UNKNOWN_METHOD_RANK

			if left_rank == right_rank then
				return left.pattern < right.pattern
			end
			return left_rank < right_rank
		end)

		if line_number >= 1 and line_number <= line_count then
			local annotation_line = M.__find_signature_end_line(bufnr, line_number)
			local indent = M.__get_line_indent(bufnr, line_number)
			vim.api.nvim_buf_set_extmark(bufnr, NAMESPACE, annotation_line - 1, 0, {
				virt_lines = {
					M.__build_method_virt_text(items, indent, names),
				},
			})
		end
	end
end

--- Find the line that ends a class or function signature
--- Decorated definitions are reported at their decorator line, and signatures
--- may span several lines, so the hint goes below the first line ending in `:`.
--- @param bufnr number
--- @param line_number number
--- @return number
function M.__find_signature_end_line(bufnr, line_number)
	local line_count = vim.api.nvim_buf_line_count(bufnr)
	if line_number < 1 or line_number > line_count then
		return line_number
	end

	local lines = vim.api.nvim_buf_get_lines(bufnr, line_number - 1, line_count, false)

	for offset, line_text in ipairs(lines) do
		-- Lua patterns cannot make a capture optional, so check the comment
		-- variant separately instead of `:%s*(#.*)?$`.
		if line_text:find(":%s*$") or line_text:find(":%s*#") then
			return line_number + offset - 1
		end
	end

	return line_number
end

function M.__build_method_virt_text(items, indent, names)
	local virt_text = {
		{ indent .. "# ", "Comment" },
	}

	for index, item in ipairs(items) do
		if index > 1 then
			table.insert(virt_text, { " · ", "Comment" })
		end

		table.insert(virt_text, { item.method, M.__method_highlight(item.method) })
		table.insert(virt_text, { " " .. item.pattern, "Comment" })
	end

	local suffix = M.__name_suffix(names)
	if suffix then
		table.insert(virt_text, { " · " .. suffix, "Comment" })
	end

	return virt_text
end

function M.__get_line_indent(bufnr, line_number)
	local line_text = vim.api.nvim_buf_get_lines(bufnr, line_number - 1, line_number, false)[1] or ""
	local indent = line_text:match("^(%s*)") or ""
	local tab = vim.bo[bufnr].expandtab and string.rep(" ", vim.bo[bufnr].shiftwidth) or "\t"
	return indent .. tab
end

function M.__method_highlight(method)
	local highlights = {
		GET = "String",
		POST = "Special",
		PUT = "Type",
		PATCH = "Identifier",
		DELETE = "WarningMsg",
		HEAD = "PreProc",
		OPTIONS = "PreProc",
	}

	return highlights[method] or "Comment"
end

return M