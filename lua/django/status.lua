--- Cache and feedback state for django.nvim.
---
--- The statusline and `:DjangoStatus` read from here. State is fed by the
--- fetcher on refresh start/result and only recomputed from the filesystem on
--- cache events, never on every render.
local M = {}

local config = require("django.config")
local utils = require("django.utils")
local cache = require("django.fetcher.cache")

--- Indexes tracked by the status module
M.INDEX_NAMES = { "DjangoViews", "DjangoModels", "completions_v2", "DjangoTemplates", "DjangoUrls" }

--- Config path of the source patterns used by each index
local PATTERN_KEYS = {
	DjangoViews = { "views", "auto_refresh", "file_watch_patterns" },
	DjangoModels = { "models", "auto_refresh", "file_watch_patterns" },
	completions_v2 = { "completions", "auto_refresh", "file_watch_patterns" },
	DjangoTemplates = { "templates", "auto_refresh", "file_watch_patterns" },
	DjangoUrls = { "urls", "auto_refresh", "file_watch_patterns" },
}

local labels = {
	ready = "ready",
	refreshing = "refreshing…",
	stale = "stale",
	error = "error",
	empty = "empty",
	idle = "—",
}

--- Per-root feedback state
--- @type table<string, table>
local roots = {}

--- Reset all tracked state (used by tests and by `:DjangoClearAllCache`)
function M.reset()
	roots = {}
end

--- Register cache-event listeners
function M.setup()
	vim.api.nvim_create_autocmd("BufWritePost", {
		group = vim.api.nvim_create_augroup("DjangoStatus", { clear = true }),
		callback = function()
			if utils.is_django_project() then
				M.__invalidate_all_watermarks()
			end
		end,
	})
end

--- Snapshot the status of a project root
--- @param root string|nil Defaults to the current buffer's project root
--- @return table
function M.state(root)
	root = root or utils.get_project_root()

	if not root then
		return {
			state = "idle",
			age = nil,
			last_error = nil,
			root = nil,
			indexes = {},
		}
	end

	local project = M.__project(root)
	return M.__compute(project, root, os.time(), M.__watermarks(root))
end

--- Render the compact statusline segment
--- @return string
function M.statusline()
	local status = config.current.status or {}
	if status.enabled == false then
		return ""
	end

	return M.__line(M.state(), status.detail == true)
end

--- Format a snapshot as `dj: <state>` and optionally append the age
--- @param snapshot table
--- @param detail boolean|nil
--- @return string
function M.__line(snapshot, detail)
	local label = labels[snapshot.state] or snapshot.state
	if detail and snapshot.age then
		label = string.format("%s (%s)", label, M.__format_age(snapshot.age))
	end
	return "dj: " .. label
end

--- Note that a cache refresh started
--- @param cache_name string
--- @param root string|nil
function M.note_start(cache_name, root)
	if not root then
		root = utils.get_project_root()
	end
	if not root then
		return
	end

	local project = M.__project(root)
	local index = project.indexes[cache_name]
	if not index then
		return
	end

	index.fetching = true
	index.started_at = os.time()
	M.__invalidate_watermarks(root)
end

--- Note the result of a cache refresh
--- @param cache_name string
--- @param root string|nil
--- @param success boolean
--- @param message string|nil
function M.note_result(cache_name, root, success, message)
	if not root then
		root = utils.get_project_root()
	end
	if not root then
		return
	end

	local project = M.__project(root)
	local index = project.indexes[cache_name]
	if not index then
		return
	end

	index.fetching = false
	if success then
		index.last_ok = os.time()
		index.last_error = nil
	else
		index.last_error = { at = os.time(), message = message or "refresh failed" }
	end

	M.__invalidate_watermarks(root)
end

--- Remember the Django version reported by the doctor probe
--- @param version string
--- @param root string|nil
function M.note_django_version(version, root)
	if not root then
		root = utils.get_project_root()
	end
	if not root or not version or version == "" then
		return
	end

	M.__project(root).django_version = version
end

--- Count entries in a cached index without running an introspection script
--- @param cache_name string
--- @param root string|nil
--- @return number|nil
function M.count(cache_name, root)
	local data = cache.read(cache_name, root)
	if not data or vim.tbl_isempty(data) then
		return nil
	end

	if cache_name == "completions_v2" then
		return vim.tbl_count(data.models or {})
	end

	if cache_name == "DjangoTemplates" or cache_name == "DjangoUrls" then
		return data.names and #data.names or nil
	end

	if vim.islist(data) then
		return #data
	end

	return vim.tbl_count(data)
end

--- Get or create the tracked state of a project root
--- @param root string
--- @return table
function M.__project(root)
	local project = roots[root]
	if project then
		return project
	end

	project = { indexes = {}, notified = false }
	for _, name in ipairs(M.INDEX_NAMES) do
		project.indexes[name] = { fetching = false }
	end

	-- Hydrate from disk so a warm cache is reported without a refresh.
	for _, name in ipairs(M.INDEX_NAMES) do
		local stat = vim.uv.fs_stat(cache.path(name, root))
		if stat then
			project.indexes[name].last_ok = stat.mtime.sec
		end
	end

	roots[root] = project
	return project
end

--- Derive the aggregate state from the tracked indexes
--- @param project table
--- @param root string
--- @param now number
--- @param watermarks table<string, number>|nil
--- @return table
function M.__compute(project, root, now, watermarks)
	local status = config.current.status or {}
	local stale_after = status.stale_after or 300
	watermarks = watermarks or {}

	local indexes = {}
	local any_fetching = false
	local any_exists = false
	local any_missing = false
	local any_stale = false
	local newest_age = nil
	local last_error = nil
	local error_at = nil

	for _, name in ipairs(M.INDEX_NAMES) do
		local info = project.indexes[name] or {}
		local stat = vim.uv.fs_stat(cache.path(name, root))
		local exists = stat ~= nil
		local fetched_at = info.last_ok or (exists and stat.mtime.sec)
		local age = fetched_at and math.max(0, now - fetched_at) or nil
		local watermark = watermarks[name]
		local stale = exists
			and fetched_at ~= nil
			and ((watermark ~= nil and fetched_at < watermark) or (age ~= nil and age > stale_after))

		if exists then
			any_exists = true
			if not newest_age or (age and age < newest_age) then
				newest_age = age
			end
		else
			any_missing = true
		end

		if info.fetching then
			any_fetching = true
		end

		if stale then
			any_stale = true
		end

		if info.last_error and (not info.last_ok or info.last_error.at >= info.last_ok) then
			if not error_at or info.last_error.at > error_at then
				error_at = info.last_error.at
				last_error = {
					cache = name,
					message = info.last_error.message,
					at = info.last_error.at,
				}
			end
		end

		indexes[name] = {
			name = name,
			exists = exists,
			age = age,
			stale = stale,
			fetching = info.fetching == true,
			last_error = info.last_error,
		}
	end

	local state
	if any_fetching then
		state = "refreshing"
	elseif last_error then
		state = "error"
	elseif not any_exists then
		state = "empty"
	elseif any_stale or any_missing then
		state = "stale"
	else
		state = "ready"
	end

	return {
		state = state,
		age = newest_age,
		last_error = last_error,
		root = root,
		indexes = indexes,
	}
end

--- Forget the computed watermarks of every tracked root
function M.__invalidate_all_watermarks()
	for _, project in pairs(roots) do
		project.watermarks = nil
	end
end

--- Forget the computed watermarks of one root
--- @param root string
function M.__invalidate_watermarks(root)
	local project = roots[root]
	if project then
		project.watermarks = nil
	end
end

--- Compute the newest source mtime for every index, cached until invalidated
--- @param root string
--- @return table<string, number>
function M.__watermarks(root)
	local project = M.__project(root)
	if project.watermarks then
		return project.watermarks
	end

	local result = {}
	for _, name in ipairs(M.INDEX_NAMES) do
		result[name] = M.__watermark(root, PATTERN_KEYS[name])
	end

	project.watermarks = result
	return result
end

--- Find the newest file matching the configured patterns
--- @param root string
--- @param path string[]
--- @return number
function M.__watermark(root, path)
	local patterns = config.current
	for _, key in ipairs(path) do
		patterns = patterns and patterns[key]
	end

	if type(patterns) ~= "table" then
		return 0
	end

	local newest = 0
	local seen = {}
	for _, pattern in ipairs(patterns) do
		local ok, files = pcall(vim.fn.globpath, root, pattern, false, true)
		if ok then
			for _, file in ipairs(files) do
				if not seen[file] then
					seen[file] = true
					local stat = vim.uv.fs_stat(file)
					if stat and stat.type == "file" and stat.mtime.sec > newest then
						newest = stat.mtime.sec
					end
				end
			end
		end
	end

	return newest
end

--- Format an age in seconds as a compact string
--- @param seconds number
--- @return string
function M.__format_age(seconds)
	seconds = math.max(0, math.floor(seconds))
	if seconds < 60 then
		return string.format("%ds", seconds)
	end
	if seconds < 3600 then
		return string.format("%dm", math.floor(seconds / 60))
	end
	if seconds < 86400 then
		return string.format("%dh", math.floor(seconds / 3600))
	end
	return string.format("%dd", math.floor(seconds / 86400))
end

return M
