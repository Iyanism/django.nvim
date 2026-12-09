--- One-time feedback after the first successful index build.
---
--- The notification is deliberately cheap: it summarizes the indexes that are
--- already on disk and never starts a fetch of its own.
local M = {}

local config = require("django.config")
local status = require("django.status")

--- Indexes summarized after the first build, in display order
local COUNTS = {
	{ cache = "completions_v2", label = "models" },
	{ cache = "DjangoViews", label = "views" },
	{ cache = "DjangoTemplates", label = "templates" },
	{ cache = "DjangoUrls", label = "URLs" },
}

--- Project roots that already produced a notification this session
--- @type table<string, boolean>
local notified = {}

--- Forget the per-session notification state
function M.reset()
	notified = {}
end

--- Register the refresh listener
function M.setup()
	vim.api.nvim_create_autocmd("User", {
		group = vim.api.nvim_create_augroup("DjangoNotify", { clear = true }),
		pattern = "DjangoDataRefreshed",
		callback = function(args)
			local data = args.data or {}
			M.__maybe_notify(data.cache_name, data.root)
		end,
	})
end

--- Notify once per root after the completion index finishes building
--- @param cache_name string|nil
--- @param root string|nil
function M.__maybe_notify(cache_name, root)
	if cache_name ~= "completions_v2" or not root then
		return
	end

	local opts = config.current.notify or {}
	if opts.on_first_index == false or notified[root] then
		return
	end

	-- Notifications are pointless in headless sessions (tests, scripts).
	if #vim.api.nvim_list_uis() == 0 then
		return
	end

	local message = M.__summary(root)
	if not message then
		return
	end

	notified[root] = true
	vim.notify(message, opts.level or vim.log.levels.INFO)
end

--- Summarize the readable indexes, omitting ones that do not exist yet
--- @param root string
--- @return string|nil
function M.__summary(root)
	local parts = {}

	for _, item in ipairs(COUNTS) do
		local count = status.count(item.cache, root)
		if count and count > 0 then
			parts[#parts + 1] = string.format("%d %s", count, item.label)
		end
	end

	if #parts == 0 then
		return nil
	end

	return "Django indexes ready: " .. table.concat(parts, ", ")
end

return M
