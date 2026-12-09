local helpers = require("helpers")
local TemplateData = require("django.templates.data")
local completion = require("django.templates.completion")
local builder = require("django.completions.core.completion_builder")

--- Build a template entry
--- @param name string
--- @param app string|nil
--- @param source string
--- @param in_project boolean
--- @return table
local function entry(name, app, source, in_project)
	return {
		name = name,
		file = "/tmp/templates/" .. name,
		app = app,
		source = source,
		in_project = in_project,
	}
end

--- Template fixture with project and third-party templates
--- @return TemplateData
local function fixture()
	local templates = {
		entry("base.html", nil, "filesystem", true),
		entry("blog/includes/pagination.html", "blog", "app", true),
		entry("blog/post_detail.html", "blog", "app", true),
		entry("blog/post_list.html", "blog", "app", true),
		entry("admin/404.html", "admin", "app", false),
	}
	local by_name = {}
	local names = {}

	for _, template in ipairs(templates) do
		by_name[template.name] = template
		table.insert(names, template.name)
	end
	table.sort(names)

	return TemplateData.new({
		schema_version = 1,
		templates = templates,
		by_name = by_name,
		names = names,
		dirs = {},
	})
end

--- Collect the labels of a completion list
--- @param items table[]
--- @return string[]
local function labels(items)
	local result = {}
	for _, item in ipairs(items) do
		table.insert(result, item.label)
	end
	return result
end

--- Find an item by label
--- @param items table[]
--- @param label string
--- @return table|nil
local function find(items, label)
	for _, item in ipairs(items) do
		if item.label == label then
			return item
		end
	end
	return nil
end

helpers.describe("template_completion", function()
	helpers.it("lists project templates by default", function()
		local items = completion.build("", fixture(), {})

		helpers.eq({
			"base.html",
			"blog/includes/pagination.html",
			"blog/post_detail.html",
			"blog/post_list.html",
		}, labels(items))
	end)

	helpers.it("includes third party templates on demand", function()
		local items = completion.build("", fixture(), { include_third_party = true })

		helpers.eq(5, #items)
		helpers.eq("admin/404.html", items[#items].label)
		helpers.ok(items[#items].sortText:sub(1, 1) == "1", "third party sorts last")
	end)

	helpers.it("filters by path prefix", function()
		local items = completion.build("blog/", fixture(), {})

		helpers.eq({
			"blog/includes/pagination.html",
			"blog/post_detail.html",
			"blog/post_list.html",
		}, labels(items))
	end)

	helpers.it("matches a path segment when no slash was typed", function()
		local items = completion.build("post", fixture(), {})

		helpers.eq({ "blog/post_detail.html", "blog/post_list.html" }, labels(items))
	end)

	helpers.it("normalizes leading path noise", function()
		local items = completion.build("./blog/post_", fixture(), {})

		helpers.eq({ "blog/post_detail.html", "blog/post_list.html" }, labels(items))
	end)

	helpers.it("returns nothing for an unknown prefix", function()
		helpers.eq({}, labels(completion.build("zzz", fixture(), {})))
	end)

	helpers.it("attaches a textEdit range around the string content", function()
		local items = completion.build("blog/", fixture(), {
			row = 3,
			content_start = 17,
			col = 22,
		})
		local item = find(items, "blog/post_list.html")

		helpers.ok(item ~= nil, "expected the post list template")
		helpers.eq("blog/post_list.html", item.textEdit.newText)
		helpers.eq(3, item.textEdit.range.start.line)
		helpers.eq(17, item.textEdit.range.start.character)
		helpers.eq(3, item.textEdit.range["end"].line)
		helpers.eq(22, item.textEdit.range["end"].character)
	end)

	helpers.it("prefers the closing quote as the edit end", function()
		local items = completion.build("blog/post", fixture(), {
			row = 0,
			content_start = 17,
			content_end = 37,
			col = 26,
		})
		local item = find(items, "blog/post_list.html")

		helpers.ok(item ~= nil, "expected the post list template")
		helpers.eq(37, item.textEdit.range["end"].character)
	end)

	helpers.it("omits textEdit without a buffer context", function()
		local item = find(completion.build("base", fixture(), {}), "base.html")

		helpers.ok(item ~= nil, "expected base.html")
		helpers.eq(nil, item.textEdit)
	end)

	helpers.it("uses the shared Django completion kind", function()
		local item = find(completion.build("base", fixture(), {}), "base.html")

		helpers.ok(item ~= nil, "expected base.html")
		helpers.eq(builder.KIND_NAME, item.kind_name)
		helpers.eq(builder.KIND_ICON, item.kind_icon)
		helpers.eq(builder.KIND_HL, item.kind_hl)
		helpers.eq("base.html", item.filterText)
		helpers.eq("base.html", item.insertText)
	end)

	helpers.it("documents the app and the physical file", function()
		local item = find(completion.build("blog/post_list", fixture(), {}), "blog/post_list.html")

		helpers.ok(item ~= nil, "expected the post list template")
		helpers.contains(item.detail, "django · template · blog")
		helpers.eq("markdown", item.documentation.kind)
		helpers.contains(item.documentation.value, "blog/post_list.html")
		helpers.contains(item.documentation.value, "`blog`")
		helpers.contains(item.documentation.value, "/tmp/templates/blog/post_list.html")
		helpers.contains(item.documentation.value, '{% include "blog/post_list.html" %}')
	end)

	helpers.it("labels project filesystem templates", function()
		local item = find(completion.build("base", fixture(), {}), "base.html")

		helpers.ok(item ~= nil, "expected base.html")
		helpers.contains(item.detail, "django · template · project")
		helpers.contains(item.documentation.value, "- app: project")
	end)
end)
