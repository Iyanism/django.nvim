--- Resolve the ORM completion context.
---
--- The tree-sitter resolver is the primary engine. LSP hover is only asked
--- when the parser sees a Django style call but cannot tell which model the
--- receiver holds, which keeps hover traffic close to zero.
local M = {}

local ts_context = require("django.completions.core.ts_context")
local hover_context = require("django.completions.core.hover_context")
local imports = require("django.completions.core.imports")
local ModelData = require("django.completions.core.model_data")

---@class DjangoCompletionContext
---@field kind "argument"|"attribute"|"meta_option"|"meta_field"
---@field model_name string Model the ORM path is rooted at
---@field method string|nil QuerySet method (argument completion only)
---@field prefix string Path typed so far
---@field arg_kind "keyword"|"positional"|"string"|"bare"|nil
---@field chain string[]|nil Receiver chain (attribute completion only)
---@field option string|nil Meta option name ("ordering", "indexes", etc.)
---@field has_descending boolean|nil Whether field prefix has "-"
---@field source "treesitter"|"hover"

--- Emit a trace event when a sink was supplied
--- @param trace function|nil
--- @param step string
--- @param message string
local function emit(trace, step, message)
	if trace then
		trace({ step = step, message = message })
	end
end

--- Resolve the completion context at a position
--- Must be called within async.run()
--- @param bufnr number
--- @param line number 0-indexed line
--- @param col number 0-indexed column
--- @param trace function|nil Optional sink for `:DjangoWhy` trace events
--- @return DjangoCompletionContext|nil
function M.parse(bufnr, line, col, trace)
	-- Meta context: class Meta options or field lists
	local meta = ts_context.meta(bufnr, line, col)
	if meta then
		if M.is_known_model(meta.model_name) then
			emit(trace, "meta", string.format("Detected %s context for %s", meta.kind, meta.model_name))
			return {
				kind = meta.kind,
				model_name = meta.model_name,
				option = meta.option,
				prefix = meta.prefix,
				has_descending = meta.has_descending,
				source = "treesitter",
			}
		end
		emit(trace, "meta", "Ignoring Meta context for unknown model " .. meta.model_name)
		return nil
	end

	local shape = ts_context.analyze(bufnr, line, col)
	if shape then
		emit(
			trace,
			"treesitter",
			string.format("Detected call `%s` with prefix `%s`", shape.method, shape.prefix)
		)

		local model_name = ts_context.receiver_model(bufnr, shape.chain, shape.scope, ModelData.get_instance())
		if model_name and M.is_known_model(model_name) then
			emit(trace, "treesitter", "Receiver resolved to " .. model_name)
			return M.__context(shape, model_name, "treesitter")
		end

		emit(trace, "treesitter", "The syntax tree could not resolve the receiver model")

		if not M.__wants_hover(bufnr, shape) then
			emit(trace, "hover", "Skipped: the receiver does not look like a Django queryset")
			return nil
		end

		emit(trace, "hover", "Asking the attached LSP clients for a hover")
		model_name = hover_context.resolve(bufnr, line, col, trace)
		if not model_name then
			emit(trace, "hover", "No QuerySet[Model] or Manager[Model] in the hover result")
			return nil
		end

		emit(trace, "hover", "Receiver resolved to " .. model_name)
		return M.__context(shape, model_name, "hover")
	end

	-- Attribute access: Post.objects. / Post.published. / qs.filter(...).
	local attribute = ts_context.attribute(bufnr, line, col)
	if not attribute then
		emit(trace, "context", "No ORM call or manager attribute at the cursor")
		return nil
	end

	local model_name = ts_context.attribute_model(bufnr, attribute.chain, attribute.scope, ModelData.get_instance())
	if not model_name or not M.is_known_model(model_name) then
		emit(trace, "attribute", "Manager attribute receiver unresolved")
		return nil
	end

	emit(trace, "attribute", "Manager attribute on " .. model_name)
	return {
		kind = "attribute",
		model_name = model_name,
		prefix = attribute.prefix,
		chain = attribute.chain,
		source = "treesitter",
	}
end

--- Check whether the runtime schema knows a model
--- @param model_name string
--- @return boolean
function M.is_known_model(model_name)
	local model_data = ModelData.get_instance()
	if not model_data then
		-- Without schema data there is nothing better to try
		return true
	end

	return model_data:get_model(model_name) ~= nil
end

--- Whether the receiver looks like a Django queryset worth a hover request
--- @param bufnr number
--- @param shape DjangoOrmContext
--- @return boolean
function M.__wants_hover(bufnr, shape)
	local chain = shape.chain
	if chain[2] == "objects" or chain[2] == "get_queryset" then
		return true
	end

	local receiver = chain[1]
	if not receiver then
		return false
	end

	local assignment = imports.assignment_chain(bufnr, receiver, shape.scope)
	if not assignment then
		return false
	end

	return assignment:find("%.objects") ~= nil or assignment:find("get_queryset") ~= nil
end

--- Build the context returned to callers
--- @param shape DjangoOrmContext
--- @param model_name string
--- @param source "treesitter"|"hover"
--- @return DjangoCompletionContext
function M.__context(shape, model_name, source)
	return {
		kind = "argument",
		model_name = model_name,
		method = shape.method,
		prefix = shape.prefix,
		arg_kind = shape.arg_kind,
		source = source,
	}
end

return M
