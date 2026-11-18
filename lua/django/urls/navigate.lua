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

--- Resolve the URL literal under the cursor
--- @param bufnr number
--- @param row number 0-indexed line
--- @param col number 0-indexed column
--- @return table|nil { literal, result }
function M.resolve_at(bufnr, row, col)
	local literal = context.string_at(bufnr, row, col)
	if not literal then
		return nil
	end

	return {
		literal = literal,
		result = M.resolve(literal.name),
	}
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

	if opts.name and opts.name ~= "" then
		result = M.resolve(opts.name)
	else
		local cursor = vim.api.nvim_win_get_cursor(0)
		local detected = M.resolve_at(bufnr, cursor[1] - 1, cursor[2])

		if not detected then
			return false
		end

		result = detected.result
	end

	if not result.cached then
		M.__refresh_and_goto(result, bufnr, opts)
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
--- @param result table
--- @param bufnr number
--- @param opts table
function M.__refresh_and_goto(result, bufnr, opts)
	fetcher.refresh_with_callback(UrlData.SCRIPT_NAME, UrlData.CACHE_NAME, { silent = true }, function(data)
		if not data then
			M.__notify_missing(result, opts, "could not load the URL index")
			return
		end

		UrlData.set_instance(data)

		local resolved = M.resolve(result.name)
		if not resolved.found then
			M.__notify_missing(resolved, opts)
			return
		end

		if vim.api.nvim_get_current_buf() ~= bufnr then
			return
		end

		M.jump(resolved)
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

	local message = string.format("URL '%s' not found", result.name)
	if reason then
		message = message .. " (" .. reason .. ")"
	end

	vim.notify(message .. "; try :DjangoUrlsRefresh", vim.log.levels.WARN)
end

return M
