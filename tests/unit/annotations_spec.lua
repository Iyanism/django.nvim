local helpers = require("helpers")
local config = require("django.config")
local annotations = require("django.annotations.views")
local fetcher = require("django.fetcher")

local NAMESPACE = vim.api.nvim_create_namespace("DjangoViewAnnotations")

--- Build a DjangoViews endpoint
--- @param name string
--- @param line number
--- @param pattern string
--- @param extra table|nil
--- @return table
local function endpoint(name, line, pattern, extra)
	local item = {
		name = name,
		view_name = name,
		qualified_name = "blog:" .. name,
		view = "project.blog.views." .. name,
		pattern = pattern,
		params = {},
		kind = "function",
		urlconf = "project.blog.urls",
		line = line,
		pos = { line, 0 },
	}

	for key, value in pairs(extra or {}) do
		item[key] = value
	end

	return item
end

--- Create a Python buffer backed by a temporary file name
--- @param lines string[]
--- @return number bufnr
--- @return string path
local function buffer(lines)
	local path = vim.fn.tempname() .. "_views.py"
	local bufnr = vim.api.nvim_create_buf(false, true)

	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
	vim.bo[bufnr].buftype = ""
	vim.bo[bufnr].filetype = "python"
	vim.bo[bufnr].expandtab = true
	vim.bo[bufnr].shiftwidth = 4
	vim.api.nvim_buf_set_name(bufnr, path)

	return bufnr, path
end

--- Render annotations with a stubbed cache
--- @param bufnr number
--- @param data table[]
--- @param opts table|nil Config overrides; defaults are restored for isolation
local function render(bufnr, data, opts)
	config.setup(opts or {})

	local cached = fetcher.get_cached_data
	local refresh = fetcher.refresh_with_callback

	fetcher.get_cached_data = function()
		return data
	end
	fetcher.refresh_with_callback = function() end

	annotations.render(bufnr)

	fetcher.get_cached_data = cached
	fetcher.refresh_with_callback = refresh
end

--- Collect the virtual lines per buffer row
--- @param bufnr number
--- @return table<number, string[]>
local function hints(bufnr)
	local marks = vim.api.nvim_buf_get_extmarks(bufnr, NAMESPACE, 0, -1, { details = true })
	local result = {}

	for _, mark in ipairs(marks) do
		local row = mark[2]
		local lines = mark[4].virt_lines or {}

		result[row] = result[row] or {}
		for _, chunks in ipairs(lines) do
			local text = {}
			for _, chunk in ipairs(chunks) do
				table.insert(text, chunk[1])
			end
			table.insert(result[row], table.concat(text))
		end
	end

	return result
end

--- Delete a scratch buffer
--- @param bufnr number
local function drop(bufnr)
	if vim.api.nvim_buf_is_valid(bufnr) then
		vim.api.nvim_buf_delete(bufnr, { force = true })
	end
end

helpers.describe("annotations_views", function()
	helpers.it("annotates a function view below its def", function()
		local bufnr, path = buffer({
			"def post_detail(request, slug):",
			'    return render(request, "blog/post_detail.html")',
		})

		render(bufnr, { endpoint("post_detail", 1, "blog/post/<slug:slug>/", { file = path }) })
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq({ "    # /blog/post/<slug>/" }, result[0])
	end)

	helpers.it("collapses shared routes into a root pattern and count", function()
		local bufnr, path = buffer({ "def post_list(request):", "    return render(request, 'x')" })
		local patterns = {
			"blog/",
			"blog/archive/<int:year>/",
			"blog/archive/<int:year>/<int:month>/",
			"blog/archive/<int:year>/<int:month>/<int:day>/",
			"blog/tag/<slug:tag>/",
			"blog/<int:year>/<int:month>/<int:day>/",
			"blog/dynamic/<slug:kind>/",
			"blog/<slug:slug>/",
		}
		local data = {}

		for index, pattern in ipairs(patterns) do
			table.insert(data, endpoint("post_list", 1, pattern, { file = path, name = "post_list_" .. index }))
		end

		render(bufnr, data)
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq({ "    # /blog/ (8 routes)" }, result[0])
	end)

	helpers.it("places decorated functions below the def", function()
		local bufnr, path = buffer({
			"@good_decorator_with_wraps",
			"def post_stats_good_decorator(request):",
			"    return JsonResponse({})",
		})

		render(bufnr, { endpoint("post_stats_good_decorator", 1, "blog/stats/good/", { file = path }) })
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq(nil, result[0])
		helpers.eq({ "    # /blog/stats/good/" }, result[1])
	end)

	helpers.it("places hints after multi-line signatures", function()
		local bufnr, path = buffer({
			"def post_detail(",
			"    request,",
			"    slug,",
			"):",
			"    return render(request, 'x')",
		})

		render(bufnr, { endpoint("post_detail", 1, "blog/post/<slug:slug>/", { file = path }) })
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq(nil, result[0])
		helpers.eq({ "    # /blog/post/<slug>/" }, result[3])
	end)

	helpers.it("annotates DRF api_view functions with their methods", function()
		local bufnr, path = buffer({
			'@api_view(["GET", "POST"])',
			"def api_post_list(request):",
			"    return Response({})",
		})
		local data = {
			endpoint("api_post_list", 1, "api/posts/", { file = path, kind = "apiview", method = "get" }),
			endpoint("api_post_list", 1, "api/posts/", { file = path, kind = "apiview", method = "post" }),
		}

		render(bufnr, data)
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq(nil, result[0])
		helpers.eq({ "    # GET /api/posts/ · POST /api/posts/" }, result[1])
	end)

	helpers.it("orders method hints canonically", function()
		local bufnr, path = buffer({ "def api_post_detail(request, pk):", "    return Response({})" })
		local data = {}

		for _, method in ipairs({ "delete", "get", "patch", "put" }) do
			table.insert(
				data,
				endpoint("api_post_detail", 1, "api/posts/<pk>/", {
					file = path,
					kind = "apiview",
					method = method,
				})
			)
		end

		render(bufnr, data)
		local result = hints(bufnr)
		drop(bufnr)

		helpers.contains(
			result[0][1],
			"GET /api/posts/<pk>/ · PUT /api/posts/<pk>/ · PATCH /api/posts/<pk>/ · DELETE /api/posts/<pk>/"
		)
	end)

	helpers.it("keeps class roots and method hints", function()
		local bufnr, path = buffer({
			"class FeaturedPostsView(View):",
			"    def get(self, request):",
			"        return render(request, 'x')",
			"",
			"    def post(self, request):",
			"        return JsonResponse({})",
		})
		local data = {
			endpoint("FeaturedPostsView", 1, "blog/featured/", { file = path, kind = "class" }),
			endpoint("FeaturedPostsView", 2, "blog/featured/", {
				file = path,
				kind = "class",
				method = "get",
			}),
			endpoint("FeaturedPostsView", 5, "blog/featured/", {
				file = path,
				kind = "class",
				method = "post",
			}),
		}

		render(bufnr, data)
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq({ "    # /blog/featured/" }, result[0])
		helpers.eq({ "        # GET /blog/featured/" }, result[1])
		helpers.eq({ "        # POST /blog/featured/" }, result[4])
	end)

	helpers.it("counts the routes of a class with several patterns", function()
		local bufnr, path = buffer({ "class ArchiveView(ListView):", "    model = Post" })
		local data = {
			endpoint("ArchiveView", 1, "blog/archive/<int:year>/", { file = path, kind = "class" }),
			endpoint("ArchiveView", 1, "blog/archive/<int:year>/<int:month>/", {
				file = path,
				kind = "class",
			}),
		}

		render(bufnr, data)
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq({ "    # /blog/archive/<year>/ (2 routes)" }, result[0])
	end)

	helpers.it("ignores views that live in another file", function()
		local bufnr = buffer({ "def post_detail(request, slug):", "    return None" })

		render(bufnr, {
			endpoint("post_detail", 1, "blog/post/<slug:slug>/", { file = "/tmp/other/views.py" }),
		})
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq({}, result)
	end)

	helpers.it("ignores DRF format suffixes", function()
		local bufnr, path = buffer({ "def post_detail(request, slug):", "    return None" })

		render(bufnr, {
			endpoint("post_detail", 1, "^blog/post/(?P<slug>[^/.]+)(?P<format>[a-z0-9]+)/?$", {
				file = path,
			}),
		})
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq({}, result)
	end)

	helpers.it("clears hints when the cache is empty", function()
		local bufnr, path = buffer({ "def post_detail(request, slug):", "    return None" })

		render(bufnr, { endpoint("post_detail", 1, "blog/post/<slug:slug>/", { file = path }) })
		helpers.ok(hints(bufnr)[0] ~= nil, "expected a hint first")

		render(bufnr, {})
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq({}, result)
	end)

	helpers.it("appends the reverse name when show_names is on", function()
		local bufnr, path = buffer({ "def post_detail(request, slug):", "    return None" })

		render(
			bufnr,
			{ endpoint("post_detail", 1, "blog/post/<slug:slug>/", { file = path }) },
			{ annotations = { views = { show_names = true } } }
		)
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq({ "    # /blog/post/<slug>/ · blog:post_detail" }, result[0])
	end)

	helpers.it("summarizes shared reverse names", function()
		local bufnr, path = buffer({ "def post_list(request):", "    return None" })
		local data = {
			endpoint("post_list", 1, "blog/", { file = path, name = "post_list", qualified_name = "blog:post_list" }),
			endpoint("post_list", 1, "blog/archive/", { file = path, name = "archive", qualified_name = "blog:archive" }),
		}

		render(bufnr, data, { annotations = { views = { show_names = true } } })
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq({ "    # /blog/ (2 routes) · 2 names" }, result[0])
	end)

	helpers.it("appends names to method hints when asked", function()
		local bufnr, path = buffer({
			"class FeaturedPostsView(View):",
			"    def get(self, request):",
			"        return None",
		})
		local data = {
			endpoint("FeaturedPostsView", 1, "blog/featured/", {
				file = path,
				kind = "class",
				qualified_name = "blog:featured_posts",
			}),
			endpoint("FeaturedPostsView", 2, "blog/featured/", {
				file = path,
				kind = "class",
				method = "get",
				qualified_name = "blog:featured_posts",
			}),
		}

		render(bufnr, data, { annotations = { views = { show_names = true } } })
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq({ "    # /blog/featured/ · blog:featured_posts" }, result[0])
		helpers.eq({ "        # GET /blog/featured/ · blog:featured_posts" }, result[1])
	end)

	helpers.it("does not render when disabled", function()
		local bufnr, path = buffer({ "def post_detail(request, slug):", "    return None" })
		local data = { endpoint("post_detail", 1, "blog/post/<slug:slug>/", { file = path }) }

		render(bufnr, data)
		helpers.ok(hints(bufnr)[0] ~= nil, "expected a hint first")

		render(bufnr, data, { annotations = { views = { enabled = false } } })
		local result = hints(bufnr)
		drop(bufnr)

		helpers.eq({}, result)
	end)

	helpers.it("toggle flips the config and re-renders", function()
		config.setup({})
		local bufnr, path = buffer({ "def post_detail(request, slug):", "    return None" })
		vim.api.nvim_set_current_buf(bufnr)

		local cached = fetcher.get_cached_data
		local refresh = fetcher.refresh_with_callback
		local data = { endpoint("post_detail", 1, "blog/post/<slug:slug>/", { file = path }) }
		fetcher.get_cached_data = function()
			return data
		end
		fetcher.refresh_with_callback = function() end

		annotations.render(bufnr)
		helpers.ok(hints(bufnr)[0] ~= nil, "expected a hint first")

		helpers.eq(false, annotations.toggle("disable"))
		helpers.eq(false, config.current.annotations.views.enabled)
		helpers.eq({}, hints(bufnr))

		helpers.eq(true, annotations.toggle())
		helpers.ok(hints(bufnr)[0] ~= nil, "expected the hints back")

		fetcher.get_cached_data = cached
		fetcher.refresh_with_callback = refresh
		config.setup({})
		drop(bufnr)
	end)
end)
