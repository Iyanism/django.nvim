local M = {}

local watcher = require("django.watcher")
local config = require("django.config")
local fetcher = require("django.fetcher")
local TemplateData = require("django.templates.data")

--- Filetypes that receive a buffer-local gd mapping
--- `html` is included, but only for buffers under a templates directory.
local GOTO_FILETYPES = {
	htmldjango = true,
	django = true,
	djangohtml = true,
	html = true,
}

--- Description attached to the buffer-local gd mapping
M.MAPPING_DESC = "Django: go to template or URL"

function M.setup()
	local templates = config.current.templates or {}
	local auto_refresh = templates.auto_refresh

	if auto_refresh and auto_refresh.file_watch_patterns then
		watcher.register("templates", auto_refresh.file_watch_patterns, function()
			M.refresh({ silent = true })
		end)
	end

	M.__setup_mappings()
end

--- Refresh the template list from the introspection script
--- @param opts table|nil
function M.refresh(opts)
	fetcher.refresh_with_callback(TemplateData.SCRIPT_NAME, TemplateData.CACHE_NAME, opts, function(data)
		if data then
			TemplateData.set_instance(data)
		end
	end)
end

--- Drop the cached instance without touching the cache file
function M.clear()
	TemplateData.clear()
end

--- Map gd in Django template buffers
--- Python buffers keep their LSP gd; they use <leader>Djt or :DjangoTemplate.
function M.__setup_mappings()
	local augroup = vim.api.nvim_create_augroup("DjangoTemplateMappings", { clear = true })

	local templates = config.current.templates or {}
	local urls = config.current.urls or {}
	if templates.goto_definition == false and urls.goto_definition == false then
		M.__unmap_buffers()
		return
	end

	vim.api.nvim_create_autocmd("FileType", {
		group = augroup,
		pattern = { "htmldjango", "django", "djangohtml", "html" },
		callback = function(args)
			M.__map_buffer(args.buf)
		end,
	})

	-- Buffers opened before setup() ran already missed the FileType event
	for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(bufnr) then
			M.__map_buffer(bufnr)
		end
	end
end

--- Add the buffer-local gd mapping when nothing else owns gd
--- @param bufnr number
function M.__map_buffer(bufnr)
	if not vim.api.nvim_buf_is_valid(bufnr) then
		return
	end

	local filetype = vim.bo[bufnr].filetype
	if not GOTO_FILETYPES[filetype] then
		return
	end

	if filetype == "html" and not M.__in_templates_dir(bufnr) then
		return
	end

	if M.__has_gd(bufnr) then
		return
	end

	vim.keymap.set("n", "gd", function()
		M.__goto_definition()
	end, { buffer = bufnr, desc = M.MAPPING_DESC })
end

--- Remove the buffer-local gd mappings this module installed
function M.__unmap_buffers()
	for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_valid(bufnr) then
			for _, map in ipairs(vim.api.nvim_buf_get_keymap(bufnr, "n")) do
				if map.lhs == "gd" and map.desc == M.MAPPING_DESC then
					pcall(vim.keymap.del, "n", "gd", { buffer = bufnr })
				end
			end
		end
	end
end

--- Whether a buffer lives under a templates directory
--- @param bufnr number
--- @return boolean
function M.__in_templates_dir(bufnr)
	local name = vim.api.nvim_buf_get_name(bufnr)
	return name:find("/templates/", 1, true) ~= nil
end

--- Whether gd is already mapped globally or in the buffer
--- @param bufnr number
--- @return boolean
function M.__has_gd(bufnr)
	for _, map in ipairs(vim.api.nvim_get_keymap("n")) do
		if map.lhs == "gd" then
			return true
		end
	end

	for _, map in ipairs(vim.api.nvim_buf_get_keymap(bufnr, "n")) do
		if map.lhs == "gd" then
			return true
		end
	end

	return false
end

--- Navigate to the template or URL under the cursor, keeping the built-in gd otherwise
function M.__goto_definition()
	if (config.current.templates or {}).goto_definition ~= false then
		local result = require("django.templates.navigate").goto_template()
		if result ~= false then
			return
		end
	end

	if (config.current.urls or {}).goto_definition ~= false then
		local result = require("django.urls.navigate").goto_url({ silent = true })
		if result ~= false then
			return
		end
	end

	vim.cmd("normal! gd")
end

M.data = TemplateData

return M
