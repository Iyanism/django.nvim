--- Explain why a completion (or diagnostic) context resolved or did not.
---
--- `:DjangoWhy` reuses the real resolver and completion builder, so the report
--- describes the same path the completion source takes. The schema checks here
--- read `ModelData.peek()` so the report itself never starts a fetch of its own.
local M = {}

local context_parser = require("django.completions.core.context_parser")
local completion_builder = require("django.completions.core.completion_builder")
local ModelData = require("django.completions.core.model_data")
local config = require("django.config")
local utils = require("django.utils")

--- Open the report for the current cursor (`:DjangoWhy [method]`)
--- @param method string|nil Method override for the completion count
function M.open(method)
	local cursor = vim.api.nvim_win_get_cursor(0)
	local bufnr = vim.api.nvim_get_current_buf()

	require("django.async").run(function()
		local lines = M.collect({
			bufnr = bufnr,
			line = cursor[1] - 1,
			col = cursor[2],
			method = method,
		})

		vim.schedule(function()
			require("django.health").__open_scratch(lines, "Close Django why")
		end)
	end)
end

--- Build the why report lines
--- @param opts table|nil { bufnr, line, col, method }
--- @return string[]
function M.collect(opts)
	opts = opts or {}
	local bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
	local line = opts.line or (vim.fn.line(".") - 1)
	local col = opts.col or (vim.fn.col(".") - 1)
	local trace = {}

	local parsed = context_parser.parse(bufnr, line, col, function(event)
		trace[#trace + 1] = event
	end)

	local lines = {
		"# django.nvim why",
		"",
		string.format("Cursor: `%s:%d:%d` (buffer %d)", M.__buffer_name(bufnr), line + 1, col, bufnr),
		"",
	}

	M.__prerequisites(lines, bufnr)
	M.__context(lines, parsed, trace, opts.method)
	M.__completion(lines, parsed, opts.method)
	M.__strings(lines, bufnr, line, col)
	M.__diagnostics(lines, bufnr)

	return lines
end

--- Append the schema, parser and LSP checks
--- @param lines string[]
--- @param bufnr number
function M.__prerequisites(lines, bufnr)
	local model_data = ModelData.peek()

	lines[#lines + 1] = "## Prerequisites"

	if model_data then
		lines[#lines + 1] = string.format("- model schema: cached (%d models)", vim.tbl_count(model_data.models))
	else
		lines[#lines + 1] = "- model schema: not cached or incompatible"
		lines[#lines + 1] = "  - hint: run `:DjangoCompletionsRefresh`"
	end

	if utils.has_treesitter_parser("python") then
		lines[#lines + 1] = "- python parser: available"
	else
		lines[#lines + 1] = "- python parser: missing"
		lines[#lines + 1] = "  - hint: install it with `:TSInstall python`"
	end

	local clients = vim.lsp.get_clients({ bufnr = bufnr })
	if #clients == 0 then
		lines[#lines + 1] = "- LSP clients: none attached to this buffer"
		lines[#lines + 1] = "  - hint: hover fallback stays disabled without a Python LSP"
	else
		local names = {}
		for _, client in ipairs(clients) do
			names[#names + 1] = client.name
		end
		table.sort(names)
		lines[#lines + 1] = "- LSP clients: " .. table.concat(names, ", ")
	end
end

--- Append the resolved context and its trace
--- @param lines string[]
--- @param parsed table|nil
--- @param trace table[]
--- @param method string|nil
function M.__context(lines, parsed, trace, method)
	lines[#lines + 1] = ""
	lines[#lines + 1] = "## Context"

	if not parsed then
		lines[#lines + 1] = "- no ORM completion context at the cursor"
	else
		lines[#lines + 1] = "- kind: `" .. parsed.kind .. "`"
		lines[#lines + 1] = "- model: `" .. parsed.model_name .. "`"

		if parsed.method then
			local suffix = method and method ~= parsed.method and " (overridden)" or ""
			lines[#lines + 1] = "- method: `" .. parsed.method .. "`" .. suffix
		end

		lines[#lines + 1] = "- prefix: `" .. (parsed.prefix or "") .. "`"
		if parsed.arg_kind then
			lines[#lines + 1] = "- argument: `" .. parsed.arg_kind .. "`"
		end
		if parsed.option then
			lines[#lines + 1] = "- Meta option: `" .. parsed.option .. "`"
		end
		lines[#lines + 1] = "- source: `" .. parsed.source .. "`"
	end

	if #trace > 0 then
		lines[#lines + 1] = ""
		lines[#lines + 1] = "### Trace"
		for _, event in ipairs(trace) do
			lines[#lines + 1] = string.format("- **%s**: %s", event.step, event.message)
		end
	end
end

--- Append the completion builder result
--- @param lines string[]
--- @param parsed table|nil
--- @param method string|nil
function M.__completion(lines, parsed, method)
	lines[#lines + 1] = ""
	lines[#lines + 1] = "## Completion"

	if not parsed then
		lines[#lines + 1] = "- skipped: nothing to complete at the cursor"
		return
	end

	local model_data = ModelData.peek()
	if not model_data then
		lines[#lines + 1] = "- skipped: the runtime schema is not cached"
		return
	end

	local items = M.__build(parsed, method)
	local effective = parsed.kind == "argument" and (method or parsed.method) or parsed.kind

	lines[#lines + 1] = "- " .. parsed.kind .. ": `" .. tostring(effective) .. "`"
	if #items == 0 then
		lines[#lines + 1] = "- items: 0 (unsupported method or argument slot)"
	else
		lines[#lines + 1] = string.format("- items: %d", #items)
	end
end

--- Run the same builder the completion source uses
--- @param parsed table
--- @param method string|nil
--- @return table[]
function M.__build(parsed, method)
	if parsed.kind == "attribute" then
		return completion_builder.build_attribute(parsed.model_name, parsed.chain)
	end

	if parsed.kind == "meta_option" or parsed.kind == "meta_field" then
		return completion_builder.build_meta(parsed)
	end

	return completion_builder.build(parsed.model_name, method or parsed.method, parsed.prefix, parsed.arg_kind)
end

--- Append template and URL detection results
--- @param lines string[]
--- @param bufnr number
--- @param line number
--- @param col number
function M.__strings(lines, bufnr, line, col)
	local filetype = vim.bo[bufnr].filetype
	local template_context = require("django.templates.context")
	local url_context = require("django.urls.context")

	lines[#lines + 1] = ""
	lines[#lines + 1] = "## Strings"

	lines[#lines + 1] = "- template: " .. M.__detected(template_context.detect(bufnr, line, col, filetype))
	lines[#lines + 1] = "- URL: " .. M.__detected(url_context.detect(bufnr, line, col, filetype))
end

--- Describe a detected string context
--- @param detected table|nil
--- @return string
function M.__detected(detected)
	if not detected then
		return "none"
	end

	local call = detected.call and ("`" .. detected.call .. "()` ") or ""
	return call .. "prefix `" .. (detected.prefix or "") .. "`"
end

--- Append diagnostics prerequisites (no findings preview)
--- @param lines string[]
--- @param bufnr number
function M.__diagnostics(lines, bufnr)
	local diagnostics = config.current.diagnostics or {}
	local pogo = false
	for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
		if client.name == "pogo" then
			pogo = true
			break
		end
	end

	lines[#lines + 1] = ""
	lines[#lines + 1] = "## Diagnostics"
	lines[#lines + 1] = string.format(
		"- static checks: %s (debounce %dms)",
		diagnostics.enabled == false and "disabled" or "enabled",
		diagnostics.debounce_ms or 300
	)
	lines[#lines + 1] = "- pogo arbitration: `" .. (diagnostics.pogo or "auto") .. "`"
	lines[#lines + 1] = "- pogo attached: " .. (pogo and "yes" or "no")
	lines[#lines + 1] = "- run `:DjangoDiagnostics` for the findings; `:DjangoDoctor` shows the full environment"
end

--- Name of a buffer for the report header
--- @param bufnr number
--- @return string
function M.__buffer_name(bufnr)
	local name = vim.api.nvim_buf_get_name(bufnr)
	return name ~= "" and name or "[No Name]"
end

return M
