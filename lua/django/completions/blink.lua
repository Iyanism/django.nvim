local utils = require("django.utils")
local async = require("django.async")
local config = require("django.config")
local context_parser = require("django.completions.core.context_parser")
local completion_builder = require("django.completions.core.completion_builder")
local template_context = require("django.templates.context")
local template_completion = require("django.templates.completion")
local TemplateData = require("django.templates.data")
local url_context = require("django.urls.context")
local url_completion = require("django.urls.completion")
local UrlData = require("django.urls.data")

local Source = {}

-- Flag to ensure highlight is set only once
local highlight_initialized = false

--- Setup highlight group for blink.cmp completion kind (called once)
local function setup_highlight()
	if highlight_initialized then
		return
	end
	highlight_initialized = true

	local hl_group = completion_builder.KIND_HL
	if vim.fn.hlexists(hl_group) == 0 or vim.tbl_isempty(vim.api.nvim_get_hl(0, { name = hl_group })) then
		vim.api.nvim_set_hl(0, hl_group, { fg = "#44b78b" }) -- Django green
	end
end

function Source.new(name)
	local self = setmetatable({}, { __index = Source })
	self.name = name

	-- Setup highlight on first source creation
	setup_highlight()

	return self
end

function Source:enabled()
	if not utils.is_django_project() then
		return false
	end

	local filetype = vim.bo.filetype
	if filetype == "python" then
		return true
	end

	local templates = config.current.templates or {}
	local urls = config.current.urls or {}
	return template_context.TEMPLATE_FILETYPES[filetype] == true
		and (templates.enabled ~= false or urls.enabled ~= false)
end

--- Trigger the source when a dot, quote, path separator or URL namespace
--- separator is typed so manager attributes, Meta options, template paths and
--- namespaced URL names are offered without a manual request
function Source.get_trigger_characters()
	return { ".", '"', "'", "/", ":" }
end

function Source:get_completions(ctx, resolve)
	async.run(function()
		local row = ctx.cursor[1] - 1
		local col = ctx.cursor[2]
		local filetype = vim.bo[ctx.bufnr].filetype

		local templates = config.current.templates or {}
		local urls = config.current.urls or {}

		if templates.enabled ~= false then
			local template = template_context.detect(ctx.bufnr, row, col, filetype)
			if template then
				local items = Source.__template_items(template, row, col)

				if #items == 0 then
					resolve()
					return
				end

				resolve({
					items = items,
					is_incomplete_forward = true,
					is_incomplete_backward = false,
				})
				return
			end
		end

		if urls.enabled ~= false then
			local url = url_context.detect(ctx.bufnr, row, col, filetype)
			if url then
				local items = Source.__url_items(url, row, col)

				if #items == 0 then
					resolve()
					return
				end

				resolve({
					items = items,
					is_incomplete_forward = true,
					is_incomplete_backward = false,
				})
				return
			end
		end

		local parsed = context_parser.parse(ctx.bufnr, row, col)

		if not parsed then
			resolve()
			return
		end

		local items
		if parsed.kind == "attribute" then
			items = completion_builder.build_attribute(parsed.model_name, parsed.chain)
		elseif parsed.kind == "meta_option" or parsed.kind == "meta_field" then
			items = completion_builder.build_meta(parsed)
		else
			items = completion_builder.build(parsed.model_name, parsed.method, parsed.prefix, parsed.arg_kind)
		end

		if #items == 0 then
			resolve()
			return
		end

		resolve({
			items = items,
			is_incomplete_forward = true,
			-- Only re-trigger backwards when a path separator was typed
			is_incomplete_backward = parsed.prefix:sub(-2) == "__",
		})
	end)
end

--- Build template completion items for a detected string context
--- @param detected table
--- @param row number
--- @param col number
--- @return table[]
function Source.__template_items(detected, row, col)
	local data = TemplateData.get_instance()
	if not data then
		return {}
	end

	local templates = config.current.templates or {}
	return template_completion.build(detected.prefix, data, {
		include_third_party = templates.include_third_party,
		row = row,
		content_start = detected.content_start,
		content_end = detected.content_end,
		col = col,
	})
end

--- Build URL completion items for a detected string context
--- @param detected table
--- @param row number
--- @param col number
--- @return table[]
function Source.__url_items(detected, row, col)
	local data = UrlData.get_instance()
	if not data then
		return {}
	end

	local urls = config.current.urls or {}
	return url_completion.build(detected.prefix, data, {
		include_third_party = urls.include_third_party,
		row = row,
		content_start = detected.content_start,
		content_end = detected.content_end,
		col = col,
	})
end

return Source
