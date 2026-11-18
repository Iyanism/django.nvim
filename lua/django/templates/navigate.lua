--- Resolve template names to files and jump to them.
---
--- Completion runs on the cache only, but navigation may need the script once:
--- a cold cache schedules a fetch, stores the result and jumps when the user is
--- still in the buffer that triggered the jump.
local M = {}

local context = require("django.templates.context")
local fetcher = require("django.fetcher")
local TemplateData = require("django.templates.data")

--- Strip path noise the user may have typed before the template name
--- @param name string|nil
--- @return string
function M.normalize(name)
	if type(name) ~= "string" then
		return ""
	end

	local normalized = vim.trim(name)
	normalized = normalized:gsub("^%./", "")
	normalized = normalized:gsub("^/+", "")
	return normalized
end

--- Resolve a template name against the template index
--- @param name string
--- @param data TemplateData|nil Defaults to the cached data
--- @return table { name, file, found, template, cached }
function M.resolve(name, data)
	local normalized = M.normalize(name)
	if data == nil then
		data = TemplateData.peek()
	end

	local template = data and data:get(normalized) or nil

	return {
		name = normalized,
		file = template and template.file or nil,
		found = template ~= nil,
		template = template,
		cached = data ~= nil,
	}
end

--- Resolve the template literal under the cursor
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

--- Open a resolved template in the current window
--- @param result table
--- @return number|nil bufnr
function M.jump(result)
	if not result or not result.file then
		return nil
	end

	if vim.fn.filereadable(result.file) ~= 1 then
		vim.notify(
			string.format("Template '%s' no longer exists: %s", result.name, result.file),
			vim.log.levels.WARN
		)
		return nil
	end

	local ok, err = pcall(vim.cmd, "edit " .. vim.fn.fnameescape(result.file))
	if not ok then
		vim.notify("Could not open template: " .. tostring(err), vim.log.levels.ERROR)
		return nil
	end

	return vim.api.nvim_get_current_buf()
end

--- Navigate to the template under the cursor or to a named template
---
--- Returns false when the cursor is not on a template literal, so a `gd`
--- mapping can fall back to its built-in behaviour. Returns nil when a fetch
--- was scheduled: the jump happens from the callback.
---
--- @param opts table|nil { name?, silent? }
--- @return table|boolean|nil
function M.goto_template(opts)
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

	M.jump(result)
	return result
end

--- Fetch the template list once, then jump if the user is still in place
--- @param result table
--- @param bufnr number
--- @param opts table
function M.__refresh_and_goto(result, bufnr, opts)
	fetcher.refresh_with_callback(
		TemplateData.SCRIPT_NAME,
		TemplateData.CACHE_NAME,
		{ silent = true },
		function(data)
			if not data then
				M.__notify_missing(result, opts, "could not load the template list")
				return
			end

			TemplateData.set_instance(data)

			local resolved = M.resolve(result.name)
			if not resolved.found then
				M.__notify_missing(resolved, opts)
				return
			end

			if vim.api.nvim_get_current_buf() ~= bufnr then
				return
			end

			M.jump(resolved)
		end
	)
end

--- Report a template that is not part of the index
--- @param result table
--- @param opts table
--- @param reason string|nil
function M.__notify_missing(result, opts, reason)
	if opts.silent then
		return
	end

	local message = string.format("Template '%s' not found", result.name)
	if reason then
		message = message .. " (" .. reason .. ")"
	end

	vim.notify(message .. "; try :DjangoTemplatesRefresh", vim.log.levels.WARN)
end

return M
