local M = {}

local watcher = require("django.watcher")
local config = require("django.config")
local fetcher = require("django.fetcher")
local UrlData = require("django.urls.data")

function M.setup()
	local urls = config.current.urls or {}
	local auto_refresh = urls.auto_refresh

	if auto_refresh and auto_refresh.file_watch_patterns then
		watcher.register("urls", auto_refresh.file_watch_patterns, function()
			M.refresh({ silent = true })
		end)
	end
end

--- Refresh the URL index from the introspection script
--- @param opts table|nil
function M.refresh(opts)
	fetcher.refresh_with_callback(UrlData.SCRIPT_NAME, UrlData.CACHE_NAME, opts, function(data)
		if data then
			UrlData.set_instance(data)
		end
	end)
end

--- Drop the cached instance without touching the cache file
function M.clear()
	UrlData.clear()
end

M.data = UrlData

return M
