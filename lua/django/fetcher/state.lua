local M = {}

local fetching = {}
local pending_timers = {}
local pending_callbacks = {}

--- Check if a cache is currently being fetched
--- @param cache_name string
--- @return boolean
function M.is_fetching(cache_name)
	return fetching[cache_name] == true
end

--- Set fetching state for a cache
--- @param cache_name string
--- @param value boolean
function M.set_fetching(cache_name, value)
	fetching[cache_name] = value
end

--- Cancel and cleanup pending timer for a cache
--- @param cache_name string
function M.cancel_pending_timer(cache_name)
	local timer = pending_timers[cache_name]
	if timer then
		timer:stop()
		timer:close()
		pending_timers[cache_name] = nil
	end
end

--- Set a pending timer for a cache
--- @param cache_name string
--- @param timer userdata
function M.set_pending_timer(cache_name, timer)
	pending_timers[cache_name] = timer
end

--- Queue a callback to run when the in-flight fetch for a cache completes
--- @param cache_name string
--- @param callback function
function M.add_pending_callback(cache_name, callback)
	local callbacks = pending_callbacks[cache_name] or {}
	callbacks[#callbacks + 1] = callback
	pending_callbacks[cache_name] = callbacks
end

--- Take and clear the queued callbacks for a cache
--- @param cache_name string
--- @return function[]
function M.take_pending_callbacks(cache_name)
	local callbacks = pending_callbacks[cache_name] or {}
	pending_callbacks[cache_name] = nil
	return callbacks
end

--- Reset all fetching state (used by `:DjangoClearAllCache` and tests)
function M.reset()
	for cache_name, _ in pairs(fetching) do
		M.cancel_pending_timer(cache_name)
	end
	fetching = {}
	pending_callbacks = {}
end

return M
