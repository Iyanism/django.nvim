--- URL name index shared by completions, health and navigation.
---
--- The payload is produced by scripts/get_urls.py and cached like the other
--- introspection data. Completion runs on the cache only: a missing cache
--- yields nil until the user refreshes or the first completion fetches it.
local fetcher = require("django.fetcher")

local UrlData = {}
UrlData.__index = UrlData

local SCRIPT_NAME = "get_urls.py"
local CACHE_NAME = "DjangoUrls"

--- Version of the JSON contract emitted by scripts/get_urls.py
local SCHEMA_VERSION = 1

local instance = nil

---@class UrlInfo
---@field name string Qualified reverse name ("blog:post_detail")
---@field short_name string Name without its namespace ("post_detail")
---@field namespace string Namespace ("blog") or ""
---@field pattern string URL pattern
---@field params string[] Path converters ("slug")
---@field view string Dotted view path
---@field file string|nil View file
---@field line number|nil View line
---@field pos number[]|nil
---@field kind "function"|"class"|"apiview"|"viewset"
---@field urlconf string Dotted urlconf module
---@field methods string[] HTTP methods for API endpoints
---@field in_project boolean
---@field url_file string|nil urlconf file holding the declaration
---@field url_line number|nil

---@class UrlData
---@field urls UrlInfo[]
---@field by_name table<string, UrlInfo>
---@field names string[] Sorted qualified names
---@field namespaces string[]
---@field schema_version number|nil

---@param data table
---@return UrlData
function UrlData.new(data)
	local self = setmetatable({}, UrlData)
	self.urls = data.urls or {}
	self.by_name = data.by_name or {}
	self.namespaces = data.namespaces or {}
	self.schema_version = data.schema_version

	self.names = data.names
	if not self.names then
		self.names = vim.fn.sort(vim.tbl_keys(self.by_name))
	end

	UrlData.__normalize(self.urls, self.by_name)

	return self
end

--- Whether a payload matches the current JSON contract
--- Missing versions are accepted so test fixtures stay valid.
---@param data table|nil
---@return boolean
function UrlData.is_current(data)
	if type(data) ~= "table" then
		return false
	end

	local version = data.schema_version
	return version == nil or version == SCHEMA_VERSION
end

--- Get the singleton instance, fetching the script when nothing is cached
--- Must be called within async.run()
---@return UrlData|nil
function UrlData.get_instance()
	if instance then
		return instance
	end

	local data = fetcher.get_or_fetch(SCRIPT_NAME, CACHE_NAME, { silent = true })
	if not UrlData.is_current(data) then
		return nil
	end

	instance = UrlData.new(data)
	return instance
end

--- Get the data without ever running the introspection script
--- Safe to call from synchronous contexts: an empty cache yields nil.
---@return UrlData|nil
function UrlData.peek()
	if instance then
		return instance
	end

	local data = fetcher.get_cached_data(CACHE_NAME)
	if not data or vim.tbl_isempty(data) or not UrlData.is_current(data) then
		return nil
	end

	instance = UrlData.new(data)
	return instance
end

--- Clear the cached instance
function UrlData.clear()
	instance = nil
end

--- Replace the cached instance with fresh script output
---@param data table
function UrlData.set_instance(data)
	if UrlData.is_current(data) then
		instance = UrlData.new(data)
	end
end

--- Get a URL by its qualified name
---@param name string
---@return UrlInfo|nil
function UrlData:get(name)
	return self.by_name[name]
end

--- All indexed URL names, including third-party ones
---@return UrlInfo[]
function UrlData:all()
	return self.urls
end

--- URLs whose view lives in the project rather than site-packages
---@return UrlInfo[]
function UrlData:in_project()
	local result = {}

	for _, url in ipairs(self.urls) do
		if url.in_project then
			table.insert(result, url)
		end
	end

	return result
end

--- Convert JSON nulls into Lua nil
--- vim.json.decode turns `null` into vim.NIL, which is truthy.
---@param urls UrlInfo[]
---@param by_name table<string, UrlInfo>
function UrlData.__normalize(urls, by_name)
	for _, url in ipairs(urls) do
		UrlData.__normalize_entry(url)
	end

	for _, url in pairs(by_name or {}) do
		UrlData.__normalize_entry(url)
	end
end

---@param url UrlInfo
function UrlData.__normalize_entry(url)
	for _, key in ipairs({ "file", "line", "pos", "url_file", "url_line" }) do
		if url[key] == vim.NIL then
			url[key] = nil
		end
	end
end

UrlData.SCRIPT_NAME = SCRIPT_NAME
UrlData.CACHE_NAME = CACHE_NAME
UrlData.SCHEMA_VERSION = SCHEMA_VERSION

return UrlData
