local helpers = require("helpers")
local UrlData = require("django.urls.data")
local completion = require("django.urls.completion")
local builder = require("django.completions.core.completion_builder")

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
		view = "project.blog.views." .. short_name,
		file = "/tmp/project/blog/views.py",
		line = 10,
		pos = { 10, 0 },
		kind = "function",
		urlconf = "project.blog.urls",
		methods = {},
		in_project = in_project,
	}
end

--- URL fixture with project and third-party names
--- @return UrlData
local function fixture()
	local detail = entry("blog:post_detail", "blog", "post_detail", true)
	detail.pattern = "blog/post/<slug:slug>/"
	detail.params = { "slug" }
	detail.view = "project.blog.views.post_detail"
	detail.line = 84
	detail.pos = { 84, 0 }
	detail.url_file = "/tmp/project/blog/urls.py"
	detail.url_line = 18

	local list = entry("blog:post_list", "blog", "post_list", true)
	list.view = "project.blog.views.post_list"

	local product = entry("shop:product-detail", "shop", "product-detail", true)
	product.view = "project.shop.views.product_detail"

	local home = entry("home", "", "home", true)
	home.view = "project.views.home"
	home.urlconf = "project.urls"

	local admin = entry("admin:index", "admin", "index", false)
	admin.view = "django.contrib.admin.sites.index"
	admin.file = "/tmp/site-packages/django/contrib/admin/sites.py"

	local urls = { admin, detail, list, home, product }
	local by_name = {}
	local names = {}

	for _, url in ipairs(urls) do
		by_name[url.name] = url
		table.insert(names, url.name)
	end
	table.sort(names)

	return UrlData.new({
		schema_version = 1,
		urls = urls,
		by_name = by_name,
		names = names,
		namespaces = { "admin", "blog", "shop" },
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

helpers.describe("url_completion", function()
	helpers.it("lists project URLs by default", function()
		local items = completion.build("", fixture(), {})

		helpers.eq({ "blog:post_detail", "blog:post_list", "home", "shop:product-detail" }, labels(items))
	end)

	helpers.it("includes third party URLs on demand", function()
		local items = completion.build("", fixture(), { include_third_party = true })

		helpers.eq(5, #items)
		helpers.eq("admin:index", items[#items].label)
		helpers.ok(items[#items].sortText:sub(1, 1) == "1", "third party sorts last")
	end)

	helpers.it("filters by namespaced prefix", function()
		local items = completion.build("blog:", fixture(), {})

		helpers.eq({ "blog:post_detail", "blog:post_list" }, labels(items))
	end)

	helpers.it("filters by a partial namespaced prefix", function()
		local items = completion.build("blog:po", fixture(), {})

		helpers.eq({ "blog:post_detail", "blog:post_list" }, labels(items))
	end)

	helpers.it("matches a short name without its namespace", function()
		local items = completion.build("post", fixture(), {})

		helpers.eq({ "blog:post_detail", "blog:post_list" }, labels(items))
	end)

	helpers.it("matches a short name segment", function()
		local items = completion.build("product", fixture(), {})

		helpers.eq({ "shop:product-detail" }, labels(items))
	end)

	helpers.it("hides third party matches unless requested", function()
		helpers.eq({}, labels(completion.build("index", fixture(), {})))
		helpers.eq({ "admin:index" }, labels(completion.build("index", fixture(), { include_third_party = true })))
	end)

	helpers.it("returns nothing for an unknown prefix", function()
		helpers.eq({}, labels(completion.build("zzz", fixture(), {})))
	end)

	helpers.it("attaches a textEdit range around the string content", function()
		local items = completion.build("blog:po", fixture(), {
			row = 3,
			content_start = 17,
			col = 24,
		})
		local item = find(items, "blog:post_list")

		helpers.ok(item ~= nil, "expected the post list URL")
		helpers.eq("blog:post_list", item.textEdit.newText)
		helpers.eq(3, item.textEdit.range.start.line)
		helpers.eq(17, item.textEdit.range.start.character)
		helpers.eq(3, item.textEdit.range["end"].line)
		helpers.eq(24, item.textEdit.range["end"].character)
	end)

	helpers.it("prefers the closing quote as the edit end", function()
		local items = completion.build("blog:post", fixture(), {
			row = 0,
			content_start = 17,
			content_end = 30,
			col = 26,
		})
		local item = find(items, "blog:post_list")

		helpers.ok(item ~= nil, "expected the post list URL")
		helpers.eq(30, item.textEdit.range["end"].character)
	end)

	helpers.it("omits textEdit without a buffer context", function()
		local item = find(completion.build("home", fixture(), {}), "home")

		helpers.ok(item ~= nil, "expected home")
		helpers.eq(nil, item.textEdit)
	end)

	helpers.it("uses the shared Django completion kind", function()
		local item = find(completion.build("home", fixture(), {}), "home")

		helpers.ok(item ~= nil, "expected home")
		helpers.eq(builder.KIND_NAME, item.kind_name)
		helpers.eq(builder.KIND_ICON, item.kind_icon)
		helpers.eq(builder.KIND_HL, item.kind_hl)
		helpers.eq("home", item.filterText)
		helpers.eq("home", item.insertText)
	end)

	helpers.it("documents the pattern, view and parameters", function()
		local item = find(completion.build("blog:post_detail", fixture(), {}), "blog:post_detail")

		helpers.ok(item ~= nil, "expected the post detail URL")
		helpers.contains(item.detail, "django · url · blog")
		helpers.eq("markdown", item.documentation.kind)
		helpers.contains(item.documentation.value, "blog/post/<slug:slug>/")
		helpers.contains(item.documentation.value, "project.blog.views.post_detail")
		helpers.contains(item.documentation.value, "views.py:84")
		helpers.contains(item.documentation.value, "`slug`")
		helpers.contains(item.documentation.value, '{% url "blog:post_detail" slug %}')
		helpers.contains(item.documentation.value, 'reverse("blog:post_detail", args=[slug])')
	end)

	helpers.it("omits parameters from examples when there are none", function()
		local item = find(completion.build("blog:post_list", fixture(), {}), "blog:post_list")

		helpers.ok(item ~= nil, "expected the post list URL")
		helpers.contains(item.documentation.value, '{% url "blog:post_list" %}')
		helpers.contains(item.documentation.value, 'reverse("blog:post_list")')
	end)

	helpers.it("labels namespace-less URLs as root", function()
		local item = find(completion.build("home", fixture(), {}), "home")

		helpers.ok(item ~= nil, "expected home")
		helpers.contains(item.detail, "django · url · root")
	end)
end)
