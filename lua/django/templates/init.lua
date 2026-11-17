local M = {}

local watcher = require("django.watcher")
local config = require("django.config")
local fetcher = require("django.fetcher")
local TemplateData = require("django.templates.data")

function M.setup()
	local templates = config.current.templates or {}
	local auto_refresh = templates.auto_refresh

	if auto_refresh and auto_refresh.file_watch_patterns then
		watcher.register("templates", auto_refresh.file_watch_patterns, function()
			M.refresh({ silent = true })
		end)
	end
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

M.data = TemplateData

return M
