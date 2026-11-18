local helpers = require("helpers")
local fetcher = require("django.fetcher")
local UrlData = require("django.urls.data")

--- Build a URL entry
--- @param name string
--- @param namespace string
--- @param short_name string
--- @param in_project boolean
--- @return table
local function entry(name, namespace, short_name, in_project)
	return {
		name = name,
		short_name = short_name,
		namespace = namespace,
		pattern = "blog/",
		params = {},
		view = "project.blog.views.post_list",
		file = "/tmp/project/blog/views.py",
		line = 10,
		pos = { 10, 0 },
		kind = "function",
		urlconf = "project.blog.urls",
		methods = {},
		in_project = in_project,
	}
end

--- Runtime fixture mirroring scripts/get_urls.py output
--- @return table
local function fixture()
	local list = entry("blog:post_list", "blog", "post_list", true)
	local detail = entry("blog:post_detail", "blog", "post_detail", true)
	detail.params = { "slug" }
	detail.url_file = "/tmp/project/blog/urls.py"
	detail.url_line = 18
	local admin = entry("admin:index", "admin", "index", false)
	admin.view = "django.contrib.admin.sites.index"
	admin.file = "/tmp/site-packages/django/contrib/admin/sites.py"

	return {
		schema_version = 1,
		urls = { admin, detail, list },
		by_name = {
			["admin:index"] = admin,
			["blog:post_detail"] = detail,
			["blog:post_list"] = list,
		},
		names = { "admin:index", "blog:post_detail", "blog:post_list" },
		namespaces = { "admin", "blog" },
	}
end

helpers.describe("url_data", function()
	helpers.it("exposes the cache contract constants", function()
		helpers.eq("get_urls.py", UrlData.SCRIPT_NAME)
		helpers.eq("DjangoUrls", UrlData.CACHE_NAME)
		helpers.eq(1, UrlData.SCHEMA_VERSION)
	end)

	helpers.it("is_current accepts missing and current versions", function()
		helpers.ok(UrlData.is_current({}))
		helpers.ok(UrlData.is_current({ schema_version = 1 }))
		helpers.ok(not UrlData.is_current({ schema_version = 2 }))
		helpers.ok(not UrlData.is_current(nil))
	end)

	helpers.it("indexes URLs by qualified name", function()
		local data = UrlData.new(fixture())

		helpers.eq(3, #data:all())
		helpers.eq(3, #data.names)
		helpers.eq("post_detail", data:get("blog:post_detail").short_name)
		helpers.eq({ "slug" }, data:get("blog:post_detail").params)
		helpers.eq(nil, data:get("missing"))
		helpers.eq({ "admin", "blog" }, data.namespaces)
	end)

	helpers.it("filters project URLs", function()
		local data = UrlData.new(fixture())
		local project = data:in_project()

		helpers.eq(2, #project)
		for _, url in ipairs(project) do
			helpers.ok(url.in_project, url.name)
		end
	end)

	helpers.it("normalizes JSON nulls", function()
		local payload = fixture()
		payload.urls[1].file = vim.NIL
		payload.urls[1].line = vim.NIL
		payload.urls[1].pos = vim.NIL
		payload.by_name["admin:index"] = {
			name = "admin:index",
			short_name = "index",
			namespace = "admin",
			pattern = "admin/",
			params = {},
			view = "django.contrib.admin.sites.index",
			file = vim.NIL,
			line = vim.NIL,
			pos = vim.NIL,
			url_file = vim.NIL,
			url_line = vim.NIL,
			kind = "function",
			urlconf = "project.urls",
			methods = {},
			in_project = false,
		}

		local data = UrlData.new(payload)

		helpers.eq(nil, data.urls[1].file)
		helpers.eq(nil, data.urls[1].line)
		helpers.eq(nil, data:get("admin:index").url_file)
		helpers.eq(nil, data:get("admin:index").url_line)
	end)

	helpers.it("derives sorted names when the payload omits them", function()
		local payload = fixture()
		payload.names = nil

		local data = UrlData.new(payload)
		helpers.eq({ "admin:index", "blog:post_detail", "blog:post_list" }, data.names)
	end)

	helpers.it("set_instance ignores stale payloads", function()
		UrlData.clear()
		UrlData.set_instance(fixture())
		UrlData.set_instance({ schema_version = 99, urls = {} })

		local data = UrlData.peek()
		UrlData.clear()

		helpers.ok(data ~= nil, "expected the current instance to survive")
		helpers.eq(3, #data.urls)
	end)

	helpers.it("peek reads the cache without running the script", function()
		local original = fetcher.get_cached_data
		fetcher.get_cached_data = function()
			return fixture()
		end

		UrlData.clear()
		local data = UrlData.peek()
		fetcher.get_cached_data = original
		UrlData.clear()

		helpers.ok(data ~= nil, "expected cached data")
		helpers.eq(3, #data.urls)
	end)

	helpers.it("peek returns nil for an empty cache", function()
		local original = fetcher.get_cached_data
		fetcher.get_cached_data = function()
			return {}
		end

		UrlData.clear()
		local data = UrlData.peek()
		fetcher.get_cached_data = original
		UrlData.clear()

		helpers.eq(nil, data)
	end)

	helpers.it("get_instance fetches the script when nothing is cached", function()
		local original = fetcher.get_or_fetch
		fetcher.get_or_fetch = function()
			return fixture()
		end

		UrlData.clear()
		local data = UrlData.get_instance()
		fetcher.get_or_fetch = original
		UrlData.clear()

		helpers.ok(data ~= nil, "expected fetched data")
		helpers.eq(3, #data.urls)
	end)

	helpers.it("get_instance rejects a stale payload", function()
		local original = fetcher.get_or_fetch
		fetcher.get_or_fetch = function()
			return { schema_version = 99 }
		end

		UrlData.clear()
		local data = UrlData.get_instance()
		fetcher.get_or_fetch = original
		UrlData.clear()

		helpers.eq(nil, data)
	end)
end)
