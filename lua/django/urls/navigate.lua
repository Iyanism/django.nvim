--- Resolve URL names to their view (or declaration) and jump to them.
---
--- Completion runs on the cache only, but navigation may need the script once:
--- a cold cache schedules a fetch, stores the result and jumps when the user is
--- still in the buffer that triggered the jump.
local M = {}

local config = require("django.config")
local context = require("django.urls.context")
local fetcher = require("django.fetcher")
local UrlData = require("django.urls.data")

--- Strip quotes and whitespace around a typed URL name
--- @param name string|nil
--- @return string
function M.normalize(name)
	if type(name) ~= "string" then
		return ""
	end

	local normalized = vim.trim(name)
	normalized = normalized:gsub("^[\"']", "")
	normalized = normalized:gsub("[\"']$", "")
	normalized = vim.trim(normalized)
	normalized = normalized:gsub("^%./", "")
	normalized = normalized:gsub("^/+", "")
	return normalized
end

--- Resolve a URL name against the URL index
--- @param name string
--- @param data UrlData|nil Defaults to the cached data
--- @return table { name, url, found, cached }
function M.resolve(name, data)
	local normalized = M.normalize(name)
	if data == nil then
		data = UrlData.peek()
	end

	local url = data and data:get(normalized) or nil

	return {
		name = normalized,
		url = url,
		found = url ~= nil,
		cached = data ~= nil,
	}
end

--- Normalize a file path for comparison
--- @param path string|nil
--- @return string|nil
local function normalize_path(path)
	if not path or path == "" then
		return nil
	end

	return vim.fs.normalize(vim.fn.fnamemodify(path, ":p"))
end

--- Resolve a `path()` declaration against the URL index
--- Named declarations match by short name within the same urlconf file;
--- unnamed ones fall back to the declaration line recorded by the script.
--- @param bufnr number
--- @param detected table From context.declaration_at()
--- @param data UrlData|nil Defaults to the cached data
--- @return table { name, url, found, cached, via }
function M.resolve_declaration(bufnr, detected, data)
	if data == nil then
		data = UrlData.peek()
	end

	local result = {
		name = detected.name or "",
		url = nil,
		found = false,
		cached = data ~= nil,
		via = "declaration",
	}

	if not data then
		return result
	end

	local buffer_path = normalize_path(vim.api.nvim_buf_get_name(bufnr))
	local url = nil

	if detected.name then
		for _, entry in ipairs(data:all()) do
			if entry.short_name == detected.name and normalize_path(entry.url_file) == buffer_path then
				url = entry
				break
			end
		end
	end

	if not url then
		for _, entry in ipairs(data:all()) do
			if
				entry.url_line
				and entry.url_line >= detected.line
				and entry.url_line <= (detected.end_line or detected.line)
				and normalize_path(entry.url_file) == buffer_path
			then
				url = entry
				break
			end
		end
	end

	if url then
		result.name = url.name
		result.url = url
		result.found = true
	end

	return result
end

--- Find the view definition at or above a position
--- @param bufnr number
--- @param row number 0-indexed line
--- @return table|nil { name, lines } candidate 1-indexed definition lines
function M.__view_definition_at(bufnr, row)
	local top = math.max(0, row - 200)
	local lines = vim.api.nvim_buf_get_lines(bufnr, top, row + 1, false)

	for offset = #lines, 1, -1 do
		local text = lines[offset]
		local name = text:match("^%s*def%s+([%a_][%w_]*)%s*%(") or text:match("^%s*class%s+([%a_][%w_]*)%s*[%(:]")
		if name then
			local def_line = top + offset
			local candidates = { def_line }
			local previous = lines[offset - 1]
			if previous and previous:match("^%s*@") then
				candidates[#candidates + 1] = def_line - 1
			end
			return { name = name, lines = candidates }
		end
	end

	return nil
end

--- Resolve the route(s) serving the view definition at a position
--- @param bufnr number
--- @param row number 0-indexed line
--- @param data UrlData|nil Defaults to the cached data
--- @return table|nil result (nil when there is no definition above the cursor)
function M.resolve_view(bufnr, row, data)
	local definition = M.__view_definition_at(bufnr, row)
	if not definition then
		return nil
	end

	if data == nil then
		data = UrlData.peek()
	end

	local result = {
		name = definition.name,
		url = nil,
		found = false,
		cached = data ~= nil,
		via = "view",
	}

	if not data then
		return result
	end

	local buffer_path = normalize_path(vim.api.nvim_buf_get_name(bufnr))
	for _, entry in ipairs(data:all()) do
		if entry.line and normalize_path(entry.file) == buffer_path then
			for _, candidate in ipairs(definition.lines) do
				if entry.line == candidate then
					result.name = entry.name
					result.url = entry
					result.found = true
					return result
				end
			end
		end
	end

	return result
end

--- Resolve the URL literal under the cursor
--- @param bufnr number
--- @param row number 0-indexed line
--- @param col number 0-indexed column
--- @return table|nil { literal, result }
function M.resolve_at(bufnr, row, col)
	local literal = context.string_at(bufnr, row, col)
	if literal then
		return {
			literal = literal,
			result = M.resolve(literal.name),
		}
	end

	local declaration = context.declaration_at(bufnr, row, col)
	if declaration then
		local result = M.resolve_declaration(bufnr, declaration)
		if result.found or declaration.name then
			return { literal = declaration, result = result }
		end
	end

	local view_result = M.resolve_view(bufnr, row)
	if view_result and (view_result.found or not view_result.cached) then
		return { result = view_result }
	end

	return nil
end

--- Pick the navigation target for a resolved URL
---
--- `urls.goto_target = "pattern"` prefers the `path()` line in the urlconf and
--- falls back to the view when the declaration was not found (router names).
--- @param result table
--- @return table|nil { name, file, line, col, target }
function M.target(result)
	local url = result and result.url
	if not url then
		return nil
	end

	-- From a view definition the interesting target is its declaration.
	if result.via == "view" and url.url_file and url.url_line then
		return { name = url.name, file = url.url_file, line = url.url_line, col = 0, target = "pattern" }
	end

	local urls = config.current.urls or {}
	if urls.goto_target == "pattern" and url.url_file and url.url_line then
		return { name = url.name, file = url.url_file, line = url.url_line, col = 0, target = "pattern" }
	end

	if url.file and url.line then
		return { name = url.name, file = url.file, line = url.line, col = 0, target = "view" }
	end

	return nil
end

--- Open a resolved URL target in the current window
--- @param result table
--- @return number|nil bufnr
function M.jump(result)
	local target = M.target(result)
	if not target then
		return nil
	end

	if vim.fn.filereadable(target.file) ~= 1 then
		vim.notify(
			string.format("URL '%s' target no longer exists: %s", target.name, target.file),
			vim.log.levels.WARN
		)
		return nil
	end

	local ok, err = pcall(vim.cmd, "edit " .. vim.fn.fnameescape(target.file))
	if not ok then
		vim.notify("Could not open URL target: " .. tostring(err), vim.log.levels.ERROR)
		return nil
	end

	local bufnr = vim.api.nvim_get_current_buf()
	local line_count = vim.api.nvim_buf_line_count(bufnr)
	local line = math.max(1, math.min(target.line or 1, line_count))
	local text = vim.api.nvim_buf_get_lines(bufnr, line - 1, line, false)[1] or ""
	local col = math.max(0, math.min(target.col or 0, #text))
	vim.api.nvim_win_set_cursor(0, { line, col })

	return bufnr
end

--- Navigate to the URL name under the cursor or to a named URL
---
--- Returns false when the cursor is not on a URL literal, so a `gd` mapping can
--- fall back to its built-in behaviour. Returns nil when a fetch was scheduled:
--- the jump happens from the callback.
---
--- @param opts table|nil { name?, silent? }
--- @return table|boolean|nil
function M.goto_url(opts)
	opts = opts or {}

	local bufnr = vim.api.nvim_get_current_buf()
	local result = nil
	local detected = nil
	local row, col

	if opts.name and opts.name ~= "" then
		result = M.resolve(opts.name)
	else
		local cursor = vim.api.nvim_win_get_cursor(0)
		row, col = cursor[1] - 1, cursor[2]
		detected = M.resolve_at(bufnr, row, col)

		if not detected then
			return false
		end

		result = detected.result
	end

	if not result.cached then
		M.__refresh_and_goto(detected, result, bufnr, row, col, opts)
		return nil
	end

	if not result.found then
		M.__notify_missing(result, opts)
		return result
	end

	if not M.jump(result) and not opts.silent then
		vim.notify(string.format("URL '%s' has no navigable target", result.name), vim.log.levels.WARN)
	end

	return result
end

--- Fetch the URL index once, then jump if the user is still in place
--- @param detected table|nil
--- @param result table
--- @param bufnr number
--- @param row number|nil
--- @param col number|nil
--- @param opts table
function M.__refresh_and_goto(detected, result, bufnr, row, col, opts)
	fetcher.refresh_with_callback(UrlData.SCRIPT_NAME, UrlData.CACHE_NAME, { silent = true }, function(data)
		if not data then
			M.__notify_missing(result, opts, "could not load the URL index")
			return
		end

		UrlData.set_instance(data)

		if vim.api.nvim_get_current_buf() ~= bufnr then
			return
		end

		local resolved = result
		if detected and row then
			local again = M.resolve_at(bufnr, row, col)
			if not again then
				return
			end
			resolved = again.result
		else
			resolved = M.resolve(result.name)
		end

		if not resolved.found then
			M.__notify_missing(resolved, opts)
			return
		end

		if not M.jump(resolved) and not opts.silent then
			vim.notify(string.format("URL '%s' has no navigable target", resolved.name), vim.log.levels.WARN)
		end
	end)
end

--- Report a URL name that is not part of the index
--- @param result table
--- @param opts table
--- @param reason string|nil
function M.__notify_missing(result, opts, reason)
	if opts.silent then
		return
	end

	local message
	if result.via == "view" then
		message = string.format("No URL route found for view '%s'", result.name)
	elseif result.via == "declaration" then
		message = string.format("URL '%s' is not in the index", result.name)
	else
		message = string.format("URL '%s' not found", result.name)
	end
	if reason then
		message = message .. " (" .. reason .. ")"
	end

	vim.notify(message .. "; try :DjangoUrlsRefresh", vim.log.levels.WARN)
end

return M
