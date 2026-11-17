local helpers = require("helpers")
local fetcher = require("django.fetcher")
local TemplateData = require("django.templates.data")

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

--- Runtime fixture mirroring scripts/get_templates.py output
--- @return table
local function fixture()
	local base = entry("base.html", nil, "filesystem", true)
	local list = entry("blog/post_list.html", "blog", "app", true)
	local admin = entry("admin/404.html", "admin", "app", false)

	return {
		schema_version = 1,
		templates = { base, list, admin },
		by_name = {
			["admin/404.html"] = admin,
			["base.html"] = base,
			["blog/post_list.html"] = list,
		},
		names = { "admin/404.html", "base.html", "blog/post_list.html" },
		dirs = {
			{ path = "/tmp/templates", app = nil, source = "filesystem", in_project = true },
			{ path = "/tmp/admin/templates", app = "admin", source = "app", in_project = false },
		},
	}
end

helpers.describe("template_data", function()
	helpers.it("exposes the cache contract constants", function()
		helpers.eq("get_templates.py", TemplateData.SCRIPT_NAME)
		helpers.eq("DjangoTemplates", TemplateData.CACHE_NAME)
		helpers.eq(1, TemplateData.SCHEMA_VERSION)
	end)

	helpers.it("is_current accepts missing and current versions", function()
		helpers.ok(TemplateData.is_current({}))
		helpers.ok(TemplateData.is_current({ schema_version = 1 }))
		helpers.ok(not TemplateData.is_current({ schema_version = 2 }))
		helpers.ok(not TemplateData.is_current(nil))
	end)

	helpers.it("indexes templates by name", function()
		local data = TemplateData.new(fixture())

		helpers.eq(3, #data:all())
		helpers.eq(3, #data.names)
		helpers.eq("blog/post_list.html", data:get("blog/post_list.html").name)
		helpers.eq(nil, data:get("missing.html"))
		helpers.eq(2, #data:get_dirs())
	end)

	helpers.it("filters project templates", function()
		local data = TemplateData.new(fixture())
		local project = data:in_project()

		helpers.eq(2, #project)
		for _, template in ipairs(project) do
			helpers.ok(template.in_project, template.name)
		end
	end)

	helpers.it("normalizes JSON null apps", function()
		local payload = fixture()
		payload.templates[1].app = vim.NIL
		payload.dirs[1].app = vim.NIL
		-- JSON duplicates objects, so by_name entries are separate tables
		payload.by_name["base.html"] = {
			name = "base.html",
			file = "/tmp/templates/base.html",
			app = vim.NIL,
			source = "filesystem",
			in_project = true,
		}

		local data = TemplateData.new(payload)

		helpers.eq(nil, data.templates[1].app)
		helpers.eq(nil, data:get("base.html").app)
		helpers.eq(nil, data:get_dirs()[1].app)
	end)

	helpers.it("derives sorted names when the payload omits them", function()
		local payload = fixture()
		payload.names = nil

		local data = TemplateData.new(payload)
		helpers.eq({ "admin/404.html", "base.html", "blog/post_list.html" }, data.names)
	end)

	helpers.it("set_instance ignores stale payloads", function()
		TemplateData.clear()
		TemplateData.set_instance(fixture())
		TemplateData.set_instance({ schema_version = 99, templates = {} })

		local data = TemplateData.peek()
		TemplateData.clear()

		helpers.ok(data ~= nil, "expected the current instance to survive")
		helpers.eq(3, #data.templates)
	end)

	helpers.it("peek reads the cache without running the script", function()
		local original = fetcher.get_cached_data
		fetcher.get_cached_data = function()
			return fixture()
		end

		TemplateData.clear()
		local data = TemplateData.peek()
		fetcher.get_cached_data = original
		TemplateData.clear()

		helpers.ok(data ~= nil, "expected cached data")
		helpers.eq(3, #data.templates)
	end)

	helpers.it("peek returns nil for an empty cache", function()
		local original = fetcher.get_cached_data
		fetcher.get_cached_data = function()
			return {}
		end

		TemplateData.clear()
		local data = TemplateData.peek()
		fetcher.get_cached_data = original
		TemplateData.clear()

		helpers.eq(nil, data)
	end)

	helpers.it("get_instance fetches the script when nothing is cached", function()
		local original = fetcher.get_or_fetch
		fetcher.get_or_fetch = function()
			return fixture()
		end

		TemplateData.clear()
		local data = TemplateData.get_instance()
		fetcher.get_or_fetch = original
		TemplateData.clear()

		helpers.ok(data ~= nil, "expected fetched data")
		helpers.eq(3, #data.templates)
	end)

	helpers.it("get_instance rejects a stale payload", function()
		local original = fetcher.get_or_fetch
		fetcher.get_or_fetch = function()
			return { schema_version = 99 }
		end

		TemplateData.clear()
		local data = TemplateData.get_instance()
		fetcher.get_or_fetch = original
		TemplateData.clear()

		helpers.eq(nil, data)
	end)
end)
