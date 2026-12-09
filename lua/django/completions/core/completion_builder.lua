local ModelData = require("django.completions.core.model_data")
local path = require("django.completions.core.path")
local config = require("django.config")

local M = {}

-- =============================================================================
-- Completion item appearance
-- =============================================================================

-- blink.cmp uses: kind_name (string), kind_icon (string), kind_hl (highlight group name)
M.KIND_NAME = "Django"
M.KIND_ICON = ""
M.KIND_HL = "BlinkCmpKindDjango" -- Highlight group (set in init.lua with Django green #44b78b)

--- Default provenance icons per completion category
M.PROVENANCE_ICONS = {
	field = "ƒ",
	relation = "→",
	lookup = "≈",
	manager = "⚙",
	meta = "◇",
	template = "󰈙",
	url = "󰌷",
}

--- Prefix a completion detail with its provenance
--- Blink has no separate menu label, so the source is folded into `detail`.
--- @param category string
--- @param detail string
--- @return string
function M.provenance(category, detail)
	local options = (config.current.completions or {}).provenance or {}
	if options.enabled == false then
		return detail
	end

	local icon = options.icons and options.icons[category]
	if icon == nil then
		icon = M.PROVENANCE_ICONS[category]
	end

	local label = options.label or "django"
	if icon and icon ~= "" then
		return string.format("%s %s · %s", icon, label, detail)
	end

	return string.format("%s · %s", label, detail)
end

-- =============================================================================
-- Relation type groups for different QuerySet methods
-- =============================================================================

-- select_related: FK, O2O only (M2M not supported)
local RELATIONS_SELECT = {
	ForeignKey = true,
	OneToOneField = true,
	OneToOneRel = true,
}

-- prefetch_related: All relation types
local RELATIONS_PREFETCH = {
	ForeignKey = true,
	OneToOneField = true,
	ManyToManyField = true,
	ManyToOneRel = true,
	OneToOneRel = true,
	ManyToManyRel = true,
}

-- filter, values, order_by, etc: All relation types for traversal
local RELATIONS_ALL = {
	ForeignKey = true,
	OneToOneField = true,
	ManyToManyField = true,
	ManyToOneRel = true,
	OneToOneRel = true,
	ManyToManyRel = true,
}

-- =============================================================================
-- Method configuration
-- =============================================================================

-- arg_style describes how the method takes field names:
--   "keyword" - filter(title=...)            (the default)
--   "string"  - order_by("title"), values("title")
local METHOD_CONFIG = {
	-- Filter-style: fields + lookups + all relations
	filter = { fields = true, lookups = true, relations = RELATIONS_ALL },
	exclude = { fields = true, lookups = true, relations = RELATIONS_ALL },
	get = { fields = true, lookups = true, relations = RELATIONS_ALL },
	get_or_create = { fields = true, lookups = true, relations = RELATIONS_ALL },
	update_or_create = { fields = true, lookups = true, relations = RELATIONS_ALL },

	-- Create/Update: fields only (no traversal)
	create = { fields = true, lookups = false, relations = nil },
	update = { fields = true, lookups = false, relations = nil },
	bulk_create = { fields = true, lookups = false, relations = nil },

	-- Field-only: fields + traversal (no lookups)
	values = { fields = true, lookups = false, relations = RELATIONS_ALL, arg_style = "string" },
	values_list = { fields = true, lookups = false, relations = RELATIONS_ALL, arg_style = "string" },
	only = { fields = true, lookups = false, relations = RELATIONS_SELECT, arg_style = "string" },
	defer = { fields = true, lookups = false, relations = RELATIONS_SELECT, arg_style = "string" },

	-- Relations-only
	select_related = { fields = false, lookups = false, relations = RELATIONS_SELECT, arg_style = "string" },
	prefetch_related = { fields = false, lookups = false, relations = RELATIONS_PREFETCH, arg_style = "string" },

	-- Order-style
	order_by = { fields = true, lookups = false, relations = RELATIONS_ALL, arg_style = "string" },
	latest = { fields = true, lookups = false, relations = nil, arg_style = "string" },
	earliest = { fields = true, lookups = false, relations = nil, arg_style = "string" },
	in_bulk = { fields = true, lookups = false, relations = nil },

	-- Annotation: field references for F() expressions
	annotate = { fields = true, lookups = false, relations = RELATIONS_ALL },
	aggregate = { fields = true, lookups = false, relations = RELATIONS_ALL },
}

--- Split prefix by "__" and return path + label_prefix
--- e.g., "author__profile__" → {"author", "profile"}, "author__profile__"
--- e.g., "author__na" → {"author"}, "author__"
--- e.g., "tit" → {}, ""
---@param prefix string
---@return string[] path
---@return string label_prefix
local function split_prefix(prefix)
	if not prefix or prefix == "" then
		return {}, ""
	end

	local parts = {}
	local remaining = prefix

	while true do
		local pos = remaining:find("__", 1, true)
		if not pos then
			break
		end
		table.insert(parts, remaining:sub(1, pos - 1))
		remaining = remaining:sub(pos + 2)
	end

	local label_prefix = ""
	if #parts > 0 then
		label_prefix = table.concat(parts, "__") .. "__"
	end

	return parts, label_prefix
end

---@class ResolveResult
---@field model string|nil Current model name
---@field label_prefix string Prefix for labels
---@field field FieldInfo|nil Terminal field (for lookups)
---@field field_name string|nil Terminal field name
---@field field_model string|nil Model containing the terminal field
---@field lookup string|nil Lookup the path already ends with

--- Follow path to find current model or terminal field
--- The resolved segments are the complete ones (the segment being typed is excluded)
---@param model_name string Starting model
---@param prefix string User input prefix
---@param model_data ModelData
---@return ResolveResult
local function resolve_path(model_name, prefix, model_data)
	local parts, label_prefix = split_prefix(prefix)

	local resolved = path.resolve(model_name, parts, model_data)

	if not resolved.ok then
		return { model = nil, label_prefix = label_prefix }
	end

	return {
		model = resolved.model,
		label_prefix = label_prefix,
		field = resolved.field,
		field_name = resolved.field_name,
		field_model = resolved.field_model,
		lookup = resolved.lookup,
	}
end

--- Build documentation for a field
---@param field FieldInfo
---@param model_name string
---@param model_data ModelData|nil
---@return table
local function build_documentation(field, model_name, model_data)
	local lines = {}

	-- For relation fields, show the related model's fields (compact format)
	if field.related_model and model_data then
		local related = model_data:get_model(field.related_model)
		if related and related.fields then
			table.insert(lines, "```python")
			table.insert(lines, "class " .. field.related_model .. ":")
			for field_name, field_info in pairs(related.fields) do
				-- Skip reverse relations and auto-generated _id fields
				if not field_name:match("_id$") and not field_info.type:match("Rel$") then
					if field_info.related_model then
						table.insert(
							lines,
							"    " .. field_name .. ": " .. field_info.type .. " → " .. field_info.related_model
						)
					else
						table.insert(lines, "    " .. field_name .. ": " .. field_info.type)
					end
				end
			end
			table.insert(lines, "```")
		end
	else
		-- For non-relation fields, show the field definition
		table.insert(lines, "```python")
		table.insert(lines, "class " .. model_name .. ":")
		table.insert(lines, "    " .. (field.definition or "# unknown"))
		table.insert(lines, "```")

		if field.choices and field.choices.values then
			table.insert(lines, "")
			table.insert(lines, "**Choices:**")
			for _, c in ipairs(field.choices.values) do
				table.insert(lines, string.format("- `%s` - %s", c.value, c.label))
			end
		end
	end

	return { kind = "markdown", value = table.concat(lines, "\n") }
end

--- Build documentation for a lookup
---@param field_name string
---@param field FieldInfo
---@param model_name string
---@param lookup string
---@param model_data ModelData
---@return table
local function build_lookup_documentation(field_name, field, model_name, lookup, model_data)
	local meta = model_data:get_lookup_metadata(lookup)
	local lines = {}

	-- Show field definition in class format
	table.insert(lines, "```python")
	table.insert(lines, "class " .. model_name .. ":")
	table.insert(lines, "    " .. (field.definition or field_name .. " = " .. field.type .. "(...)"))
	table.insert(lines, "```")

	if meta then
		table.insert(lines, "")
		table.insert(lines, "**Lookup:** `" .. lookup .. "`")
		table.insert(lines, meta.description)
		table.insert(lines, "")
		table.insert(lines, "```sql")
		table.insert(lines, meta.sql)
		table.insert(lines, "```")
	end

	return { kind = "markdown", value = table.concat(lines, "\n") }
end

--- Create a field completion item
---@param name string
---@param field FieldInfo
---@param label_prefix string
---@param model_name string
---@param model_data ModelData
---@return table
local function make_field_item(name, field, label_prefix, model_name, model_data)
	local detail = field.type
	if field.related_model then
		detail = field.type .. " → " .. field.related_model
	end
	local category = field.related_model and "relation" or "field"
	return {
		label = label_prefix .. name,
		kind_name = M.KIND_NAME,
		kind_icon = M.KIND_ICON,
		kind_hl = M.KIND_HL,
		detail = M.provenance(category, detail),
		documentation = build_documentation(field, model_name, model_data),
	}
end

--- Create a lookup completion item
---@param name string
---@param field FieldInfo
---@param lookup string
---@param label_prefix string
---@param model_name string
---@param model_data ModelData
---@return table
local function make_lookup_item(name, field, lookup, label_prefix, model_name, model_data)
	return {
		label = label_prefix .. name .. "__" .. lookup,
		kind_name = M.KIND_NAME,
		kind_icon = M.KIND_ICON,
		kind_hl = M.KIND_HL,
		detail = M.provenance("lookup", field.type),
		documentation = build_lookup_documentation(name, field, model_name, lookup, model_data),
	}
end

--- Check if field type is allowed by the relation config
---@param field_type string
---@param allowed_relations table|nil
---@return boolean
local function is_allowed_relation(field_type, allowed_relations)
	if not allowed_relations then
		return false
	end
	return allowed_relations[field_type] == true
end

-- =============================================================================
-- Public API
-- =============================================================================

--- Build completion items for Django QuerySet methods
---@param model_name string Model name (e.g., "Post")
---@param method string QuerySet method (e.g., "filter")
---@param prefix string User input prefix (e.g., "author__")
---@param arg_kind string|nil Argument slot being typed (see ts_context)
---@return table[] items Blink completion items
function M.build(model_name, method, prefix, arg_kind)
	local model_data = ModelData.get_instance()
	if not model_data then
		return {}
	end

	local config = METHOD_CONFIG[method]
	if not config then
		return {}
	end

	local style = M.__arg_style(config, arg_kind)
	if not style then
		return {}
	end

	local resolved = resolve_path(model_name, prefix, model_data)

	-- A lookup cannot be followed by another segment
	if resolved.lookup then
		return {}
	end

	-- A relation was traversed: show the fields of the related model
	if resolved.model then
		return M.__build_field_items(resolved, config, style, model_data)
	end

	-- Terminal field case: show lookups only
	if resolved.field then
		return M.__build_lookup_items(resolved, config, style, model_data)
	end

	return {}
end

--- Decide how the current argument slot should be completed
--- Returns nil when the slot holds something else than a field name, for
--- example a value string in filter(title="...").
---@param config table Method configuration
---@param arg_kind string|nil
---@return string|nil style "keyword"|"string"
function M.__arg_style(config, arg_kind)
	local configured = config.arg_style or "keyword"

	if arg_kind == nil or arg_kind == "bare" then
		return configured
	end

	if arg_kind == "keyword" then
		return "keyword"
	end

	if arg_kind == "positional" or arg_kind == "string" then
		return configured == arg_kind and arg_kind or nil
	end

	return nil
end

-- =============================================================================
-- Private helpers
-- =============================================================================

--- Build lookup completion items for a terminal field
---@param resolved ResolveResult
---@param config table Method configuration
---@param style string Argument style
---@param model_data ModelData
---@return table[]
function M.__build_lookup_items(resolved, config, style, model_data)
	if not config.lookups or style ~= "keyword" then
		return {}
	end

	local items = {}
	for _, lookup in ipairs(model_data:get_lookups_for_type(resolved.field.type)) do
		table.insert(items, {
			label = resolved.label_prefix .. lookup,
			kind_name = M.KIND_NAME,
			kind_icon = M.KIND_ICON,
			kind_hl = M.KIND_HL,
			detail = M.provenance("lookup", resolved.field.type),
			documentation = build_lookup_documentation(
				resolved.field_name,
				resolved.field,
				resolved.field_model,
				lookup,
				model_data
			),
		})
	end
	return items
end

--- Build field completion items for a model
---@param resolved ResolveResult
---@param config table Method configuration
---@param style string Argument style
---@param model_data ModelData
---@return table[]
function M.__build_field_items(resolved, config, style, model_data)
	local model = model_data:get_model(resolved.model)
	if not model or not model.fields then
		return {}
	end

	local items = {}

	if config.fields and model.pk then
		table.insert(items, M.__make_pk_item(resolved.model, model.pk, resolved.label_prefix, model_data))
	end

	for _, name in ipairs(vim.fn.sort(vim.tbl_keys(model.fields))) do
		local field = model.fields[name]
		local is_relation = field.related_model ~= nil

		-- Filter by relation type
		if is_relation then
			if not is_allowed_relation(field.type, config.relations) then
				goto continue
			end
		else
			-- Non-relation field: skip if relations-only mode
			if not config.fields then
				goto continue
			end
		end

		-- Add field item
		table.insert(items, make_field_item(name, field, resolved.label_prefix, resolved.model, model_data))

		-- Add lookup items (non-relation fields only)
		if config.lookups and style == "keyword" and not is_relation then
			for _, lookup in ipairs(model_data:get_lookups_for_type(field.type)) do
				table.insert(
					items,
					make_lookup_item(name, field, lookup, resolved.label_prefix, resolved.model, model_data)
				)
			end
		end

		::continue::
	end

	return items
end

--- Build the pk alias completion item
---@param model_name string
---@param pk_name string Primary key field name
---@param label_prefix string
---@param model_data ModelData
---@return table
function M.__make_pk_item(model_name, pk_name, label_prefix, model_data)
	local pk_field = model_data:get_field(model_name, pk_name)
	local pk_type = pk_field and pk_field.type or "AutoField"

	return {
		label = label_prefix .. "pk",
		kind_name = M.KIND_NAME,
		kind_icon = M.KIND_ICON,
		kind_hl = M.KIND_HL,
		detail = M.provenance("field", pk_type .. " (pk alias)"),
		documentation = {
			kind = "markdown",
			value = string.format(
				"```python\nclass %s:\n    pk = %s  # alias of %s\n```",
				model_name,
				pk_type,
				pk_name
			),
		},
	}
end

-- =============================================================================
-- Manager and queryset attribute completion
-- =============================================================================

--- Find the manager a receiver chain goes through
--- @param model_name string
--- @param chain string[]
--- @param model_data ModelData
--- @return string|nil
function M.__manager_name(model_name, chain, model_data)
	for index = 2, #chain do
		local segment = chain[index]
		if segment ~= "()" and model_data:get_manager(model_name, segment) then
			return segment
		end
	end

	-- Fallback for schemas without manager data
	for index = 2, #chain do
		if chain[index] == "objects" then
			return "objects"
		end
	end

	local default = model_data:get_default_manager(model_name)
	return default and default.name or nil
end

--- Create a manager or queryset method completion item
---@param receiver string Receiver label, e.g. "Post.objects"
---@param name string Method name
---@param meta MethodInfo|nil
---@param detail string
---@return table
function M.__make_method_item(receiver, name, meta, detail)
	local signature = meta and meta.signature or "()"
	local lines = {
		"```python",
		string.format("%s.%s%s", receiver, name, signature),
		"```",
	}

	if meta and meta.doc and meta.doc ~= "" then
		table.insert(lines, "")
		table.insert(lines, meta.doc)
	end

	return {
		label = name,
		kind_name = M.KIND_NAME,
		kind_icon = M.KIND_ICON,
		kind_hl = M.KIND_HL,
		detail = M.provenance("manager", detail),
		documentation = { kind = "markdown", value = table.concat(lines, "\n") },
	}
end

--- Build completion items for a manager or queryset attribute access
--- @param model_name string Model the receiver resolves to
--- @param chain string[] Receiver chain, e.g. { "Post", "objects" }
--- @return table[] items Blink completion items
function M.build_attribute(model_name, chain)
	local model_data = ModelData.get_instance()
	if not model_data then
		return {}
	end

	local manager_name = M.__manager_name(model_name, chain, model_data)
	local manager = manager_name and model_data:get_manager(model_name, manager_name) or nil
	local receiver = model_name .. "." .. (manager_name or "objects")

	local items = {}
	local seen = {}

	local function add(name, meta, detail)
		if seen[name] then
			return
		end

		seen[name] = true
		table.insert(items, M.__make_method_item(receiver, name, meta, detail))
	end

	if manager then
		for _, name in ipairs(vim.fn.sort(vim.tbl_keys(manager.methods or {}))) do
			add(name, manager.methods[name], "Manager method")
		end

		for _, name in ipairs(vim.fn.sort(vim.tbl_keys(manager.queryset_methods or {}))) do
			add(name, manager.queryset_methods[name], "QuerySet method")
		end
	end

	local builtin = model_data:get_queryset_methods()
	for _, name in ipairs(vim.fn.sort(vim.tbl_keys(builtin))) do
		add(name, builtin[name], "QuerySet method")
	end

	return items
end

-- =============================================================================
-- Model.Meta options and field completions
-- =============================================================================

local META_OPTIONS = {
	{
		name = "abstract",
		detail = "bool",
		doc = "Whether this model is an abstract base class.",
	},
	{
		name = "app_label",
		detail = "str",
		doc = "The name of the application this model belongs to.",
	},
	{
		name = "auto_created",
		detail = "bool",
		doc = "Whether this model was automatically created.",
	},
	{
		name = "base_manager_name",
		detail = "str",
		doc = "The name of the manager to use for the model's base manager.",
	},
	{
		name = "constraints",
		detail = "list[Constraint]",
		doc = "A list of constraints to define on the model (e.g. UniqueConstraint, CheckConstraint).",
	},
	{
		name = "db_table",
		detail = "str",
		doc = "The name of the database table to use for the model.",
	},
	{
		name = "db_table_comment",
		detail = "str",
		doc = "Comment on the database table.",
	},
	{
		name = "db_tablespace",
		detail = "str",
		doc = "The name of the database tablespace to use for this model.",
	},
	{
		name = "default_manager_name",
		detail = "str",
		doc = "The name of the manager to use for the model's default manager.",
	},
	{
		name = "default_permissions",
		detail = "tuple[str, ...]",
		doc = "The default permissions for the model (defaults to ('add', 'change', 'delete', 'view')).",
	},
	{
		name = "default_related_name",
		detail = "str",
		doc = "The default name to use for reverse relations from related models.",
	},
	{
		name = "get_latest_by",
		detail = "str | list[str]",
		doc = "Field name or list of field names for the latest() and earliest() methods.",
	},
	{
		name = "indexes",
		detail = "list[Index]",
		doc = "A list of indexes to define on the model (e.g. models.Index(fields=[...])).",
	},
	{
		name = "managed",
		detail = "bool",
		doc = "Whether Django will manage the database table lifecycle for this model.",
	},
	{
		name = "order_with_respect_to",
		detail = "str",
		doc = "Makes this object orderable with respect to the given foreign key field.",
	},
	{
		name = "ordering",
		detail = "list[str]",
		doc = "The default ordering for the model when obtaining lists of objects.",
	},
	{
		name = "permissions",
		detail = "list[tuple[str, str]]",
		doc = "Extra permissions to enter into the permissions table when creating this object.",
	},
	{
		name = "proxy",
		detail = "bool",
		doc = "Whether this model is a proxy model for another model.",
	},
	{
		name = "required_db_features",
		detail = "list[str]",
		doc = "List of database features the current database backend must have to support this model.",
	},
	{
		name = "required_db_vendor",
		detail = "str",
		doc = "Name of a database backend vendor to which this model is specific.",
	},
	{
		name = "select_on_save",
		detail = "bool",
		doc = "Determines if Django will use the pre-1.6 save algorithm.",
	},
	{
		name = "unique_together",
		detail = "list[tuple[str, ...]]",
		doc = "Sets of field names that, taken together, must be unique.",
	},
	{
		name = "verbose_name",
		detail = "str",
		doc = "A human-readable name for the object, singular.",
	},
	{
		name = "verbose_name_plural",
		detail = "str",
		doc = "The plural name for the object.",
	},
}

--- Build completion items for top-level Meta options
--- @param model_name string
--- @param prefix? string
--- @return table[]
function M.build_meta_options(model_name, prefix)
	local items = {}

	for _, opt in ipairs(META_OPTIONS) do
		table.insert(items, {
			label = opt.name,
			kind_name = M.KIND_NAME,
			kind_icon = M.KIND_ICON,
			kind_hl = M.KIND_HL,
			detail = M.provenance("meta", "Meta option (" .. opt.detail .. ")"),
			documentation = {
				kind = "markdown",
				value = string.format("```python\nclass %s:\n    class Meta:\n        %s: %s\n```\n\n%s", model_name, opt.name, opt.detail, opt.doc),
			},
		})
	end

	return items
end

--- Build completion items for field-list contexts in Meta (ordering, get_latest_by, unique_together, Index, UniqueConstraint)
--- @param model_name string
--- @param option string|nil Option name ("ordering", "get_latest_by", "unique_together", "indexes", "constraints")
--- @param prefix? string Field prefix typed so far
--- @param has_descending? boolean Whether the field prefix begins with "-"
--- @return table[]
function M.build_meta_fields(model_name, option, prefix, has_descending)
	local model_data = ModelData.get_instance()
	if not model_data then
		return {}
	end

	local model = model_data:get_model(model_name)
	if not model or not model.fields then
		return {}
	end

	local items = {}
	local can_descend = option == "ordering" or option == "get_latest_by" or option == "indexes"

	-- Include pk if model has primary key
	if model.pk then
		local pk_label = has_descending and ("-" .. model.pk) or model.pk
		table.insert(items, {
			label = pk_label,
			kind_name = M.KIND_NAME,
			kind_icon = M.KIND_ICON,
			kind_hl = M.KIND_HL,
			detail = M.provenance("meta", "AutoField (pk)"),
			documentation = {
				kind = "markdown",
				value = string.format("```python\nclass %s:\n    %s: primary key\n```", model_name, model.pk),
			},
		})
	end

	for _, name in ipairs(vim.fn.sort(vim.tbl_keys(model.fields))) do
		local field = model.fields[name]

		-- Skip reverse relations (Meta field lists only accept concrete model fields)
		if field.type:match("Rel$") then
			goto continue
		end

		local label = has_descending and ("-" .. name) or name
		local detail = field.type
		if has_descending then
			detail = detail .. " (descending)"
		end

		table.insert(items, {
			label = label,
			kind_name = M.KIND_NAME,
			kind_icon = M.KIND_ICON,
			kind_hl = M.KIND_HL,
			detail = M.provenance("meta", detail),
			documentation = build_documentation(field, model_name, model_data),
		})

		if can_descend and not has_descending and (prefix == nil or prefix == "" or prefix:sub(1, 1) == "-") then
			table.insert(items, {
				label = "-" .. name,
				kind_name = M.KIND_NAME,
				kind_icon = M.KIND_ICON,
				kind_hl = M.KIND_HL,
				detail = M.provenance("meta", field.type .. " (descending)"),
				documentation = build_documentation(field, model_name, model_data),
			})
		end

		::continue::
	end

	return items
end

--- Build completion items for Meta context
--- @param context table Context from context_parser or ts_context.meta
--- @return table[]
function M.build_meta(context)
	if context.kind == "meta_option" then
		return M.build_meta_options(context.model_name, context.prefix)
	elseif context.kind == "meta_field" then
		return M.build_meta_fields(context.model_name, context.option, context.prefix, context.has_descending)
	end
	return {}
end

return M
