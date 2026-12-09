local M = {}

local cache = require("django.fetcher.cache")
local executor = require("django.fetcher.executor")
local state = require("django.fetcher.state")
local status = require("django.status")

--- Refresh data from script (async, must be called within async.run())
--- @param script_name string Script filename
--- @param cache_name string Cache identifier
--- @param opts table|nil Options: { delay = number, silent = boolean }
--- @return table|nil data
function M.refresh(script_name, cache_name, opts)
	return M.__fetch(script_name, cache_name, opts)
end

--- Refresh data from script with callback
--- @param script_name string Script filename
--- @param cache_name string Cache identifier
--- @param opts table|nil Options: { delay = number, silent = boolean }
--- @param callback function|nil Callback that receives data
function M.refresh_with_callback(script_name, cache_name, opts, callback)
	local async = require("django.async")
	async.run(function()
		-- A fetch is already running for this cache: queue the callback so it
		-- receives the real result instead of the (possibly empty) cache.
		if callback and state.is_fetching(cache_name) then
			state.add_pending_callback(cache_name, callback)
			return
		end

		local data = M.__fetch(script_name, cache_name, opts)
		if callback then
			callback(data)
		end
	end)
end

--- Get cached data or fetch from script (async, must be called within async.run())
--- @param script_name string Script filename
--- @param cache_name string Cache identifier
--- @param opts table|nil Options: { delay = number, silent = boolean }
--- @return table|nil data
function M.get_or_fetch(script_name, cache_name, opts)
	local data = M.get_cached_data(cache_name)

	if data and not vim.tbl_isempty(data) then
		return data
	end

	return M.__fetch(script_name, cache_name, opts)
end

--- Get cached data (synchronous)
--- @param cache_name string Cache identifier
--- @return table data
function M.get_cached_data(cache_name)
	return cache.read(cache_name)
end

--- Internal fetch function (async)
--- @param script_name string Script filename
--- @param cache_name string Cache identifier
--- @param opts table|nil Options
--- @return table|nil data
function M.__fetch(script_name, cache_name, opts)
	local async = require("django.async")

	opts = opts or {}
	local delay = opts.delay or 0
	local silent = opts.silent or false

	-- Cancel pending timer if exists
	state.cancel_pending_timer(cache_name)

	-- Wait if delay specified
	if delay > 0 then
		async.wait(delay)
	end

	-- Resolve the project root once: buffer switches during the async fetch
	-- must not change cache paths mid-flight
	local root = require("django.utils").get_project_root()

	-- Check if already fetching
	if state.is_fetching(cache_name) then
		if not silent then
			vim.notify("Django " .. cache_name .. " refresh already in progress", vim.log.levels.DEBUG)
		end
		return cache.read(cache_name, root)
	end

	state.set_fetching(cache_name, true)
	status.note_start(cache_name, root)

	local ok, result = pcall(function()
		return M.__fetch_and_store(script_name, cache_name, silent, root)
	end)

	-- Always reset fetching state, even if the async fetch failed
	state.set_fetching(cache_name, false)

	if not ok then
		cache.discard(cache_name, root)
		status.note_result(cache_name, root, false, tostring(result))
		if not silent then
			vim.notify(
				"Failed to refresh Django " .. cache_name .. ": " .. tostring(result),
				vim.log.levels.ERROR
			)
		end
		local data = cache.read(cache_name, root)
		M.__flush_pending_callbacks(cache_name, data)
		return data
	end

	M.__flush_pending_callbacks(cache_name, result)
	return result
end

--- Run callbacks queued while this fetch was in flight
--- @param cache_name string
--- @param data table|nil
function M.__flush_pending_callbacks(cache_name, data)
	for _, callback in ipairs(state.take_pending_callbacks(cache_name)) do
		local ok, err = pcall(callback, data)
		if not ok then
			vim.schedule(function()
				vim.notify("Django refresh callback failed: " .. tostring(err), vim.log.levels.ERROR)
			end)
		end
	end
end

--- Execute script and store its result (async)
--- @param script_name string Script filename
--- @param cache_name string Cache identifier
--- @param silent boolean Suppress notifications
--- @param root string|nil Project root pinned by the caller
--- @return table|nil data
function M.__fetch_and_store(script_name, cache_name, silent, root)
	if not silent then
		vim.notify("Fetching Django " .. cache_name .. "...", vim.log.levels.INFO)
	end

	-- Execute script
	local result = executor.run(script_name, cache_name, root)

	-- Process result
	local result_obj
	if result.code ~= 0 then
		result_obj = executor.parse_error(cache_name, root)
	else
		result_obj = executor.parse_result(cache_name, root)
	end

	-- Handle success/failure
	if result_obj.success then
		cache.commit(cache_name, root)
		status.note_result(cache_name, root, true, result_obj.message)
		vim.api.nvim_exec_autocmds("User", {
			pattern = "DjangoDataRefreshed",
			data = { cache_name = cache_name, root = root },
		})
	else
		cache.discard(cache_name, root)
		status.note_result(cache_name, root, false, result_obj.message)
		vim.api.nvim_exec_autocmds("User", {
			pattern = "DjangoDataRefreshFailed",
			data = { cache_name = cache_name, root = root, message = result_obj.message },
		})
	end

	if not silent then
		vim.notify(result_obj.message, result_obj.level)
	end

	return result_obj.data
end

return M
