--- Template discovery data shared by completions, health and navigation.
---
--- The payload is produced by scripts/get_templates.py and cached like the
--- ORM schema. Completion runs on the cache only: a missing cache yields nil
--- until the user refreshes or the first completion fetches it.
local fetcher = require("django.fetcher")

local TemplateData = {}
TemplateData.__index = TemplateData

local SCRIPT_NAME = "get_templates.py"
local CACHE_NAME = "DjangoTemplates"

--- Version of the JSON contract emitted by scripts/get_templates.py
local SCHEMA_VERSION = 1

local instance = nil

---@class TemplateInfo
---@field name string Relative template name ("blog/post_detail.html")
---@field file string Absolute path on disk
---@field app string|nil App label the template belongs to
---@field source "filesystem"|"app"
---@field in_project boolean Whether the template lives in the project

---@class TemplateDirInfo
---@field path string
---@field app string|nil
---@field source "filesystem"|"app"
---@field in_project boolean

---@class TemplateData
---@field templates TemplateInfo[]
---@field by_name table<string, TemplateInfo>
---@field names string[] Sorted template names
---@field dirs TemplateDirInfo[]
---@field schema_version number|nil

---@param data table
---@return TemplateData
function TemplateData.new(data)
	local self = setmetatable({}, TemplateData)
	self.templates = data.templates or {}
	self.by_name = data.by_name or {}
	self.dirs = data.dirs or {}
	self.schema_version = data.schema_version

	self.names = data.names
	if not self.names then
		self.names = vim.fn.sort(vim.tbl_keys(self.by_name))
	end

	TemplateData.__normalize(self.templates, self.by_name, self.dirs)

	return self
end

--- Whether a payload matches the current JSON contract
--- Missing versions are accepted so test fixtures stay valid.
---@param data table|nil
---@return boolean
function TemplateData.is_current(data)
	if type(data) ~= "table" then
		return false
	end

	local version = data.schema_version
	return version == nil or version == SCHEMA_VERSION
end

--- Get the singleton instance, fetching the script when nothing is cached
--- Must be called within async.run()
---@return TemplateData|nil
function TemplateData.get_instance()
	if instance then
		return instance
	end

	local data = fetcher.get_or_fetch(SCRIPT_NAME, CACHE_NAME, { silent = true })
	if not TemplateData.is_current(data) then
		return nil
	end

	instance = TemplateData.new(data)
	return instance
end

--- Get the data without ever running the introspection script
--- Safe to call from synchronous contexts: an empty cache yields nil.
---@return TemplateData|nil
function TemplateData.peek()
	if instance then
		return instance
	end

	local data = fetcher.get_cached_data(CACHE_NAME)
	if not data or vim.tbl_isempty(data) or not TemplateData.is_current(data) then
		return nil
	end

	instance = TemplateData.new(data)
	return instance
end

--- Clear the cached instance
function TemplateData.clear()
	instance = nil
end

--- Replace the cached instance with fresh script output
---@param data table
function TemplateData.set_instance(data)
	if TemplateData.is_current(data) then
		instance = TemplateData.new(data)
	end
end

--- Get a template by its relative name
---@param name string
---@return TemplateInfo|nil
function TemplateData:get(name)
	return self.by_name[name]
end

--- All discovered templates, including third-party ones
---@return TemplateInfo[]
function TemplateData:all()
	return self.templates
end

--- Templates that live in the project rather than site-packages
---@return TemplateInfo[]
function TemplateData:in_project()
	local result = {}

	for _, template in ipairs(self.templates) do
		if template.in_project then
			table.insert(result, template)
		end
	end

	return result
end

--- Template search directories
---@return TemplateDirInfo[]
function TemplateData:get_dirs()
	return self.dirs
end

--- Convert JSON nulls into Lua nil
--- vim.json.decode turns `null` into vim.NIL, which is truthy.
---@param templates TemplateInfo[]
---@param by_name table<string, TemplateInfo>
---@param dirs TemplateDirInfo[]
function TemplateData.__normalize(templates, by_name, dirs)
	for _, template in ipairs(templates) do
		if template.app == vim.NIL then
			template.app = nil
		end
	end

	for _, template in pairs(by_name or {}) do
		if template.app == vim.NIL then
			template.app = nil
		end
	end

	for _, dir in ipairs(dirs) do
		if dir.app == vim.NIL then
			dir.app = nil
		end
	end
end

TemplateData.SCRIPT_NAME = SCRIPT_NAME
TemplateData.CACHE_NAME = CACHE_NAME
TemplateData.SCHEMA_VERSION = SCHEMA_VERSION

return TemplateData
