local helpers = require("helpers")
local config = require("django.config")
local utils = require("django.utils")
local fetcher = require("django.fetcher")
local UrlData = require("django.urls.data")
local navigate = require("django.urls.navigate")

--- Build a URL entry
--- @param name string
--- @param namespace string
--- @param short_name string
--- @param in_project boolean
--- @param file string|nil
--- @param line number|nil
--- @return table
local function entry(name, namespace, short_name, in_project, file, line)
	return {
		name = name,
		short_name = short_name,
		namespace = namespace,
		pattern = "blog/",
		params = {},
		view = "project.blog.views." .. short_name,
		file = file,
		line = line,
		pos = line and { line, 0 } or nil,
		kind = "function",
		urlconf = "project.blog.urls",
		methods = {},
		in_project = in_project,
	}
end

--- URL fixture; file overrides let navigation tests use real files
--- @param files table<string, string>|nil
--- @return table
local function fixture(files)
	files = files or {}

	local detail = entry(
		"blog:post_detail",
		"blog",
		"post_detail",
		true,
		files.view or "/tmp/project/blog/views.py",
		5
	)
	detail.url_file = files.urlconf
	detail.url_line = files.urlconf and 3 or nil

	local list = entry("blog:post_list", "blog", "post_list", true, files.list or "/tmp/project/blog/views.py", 8)
	local router = entry(
		"blog:category-list",
		"blog",
		"category-list",
		true,
		files.router or "/tmp/project/blog/viewsets.py",
		97
	)
	local admin = entry(
		"admin:index",
		"admin",
		"index",
		false,
		"/tmp/site-packages/django/contrib/admin/sites.py",
		557
	)

	local urls = { admin, detail, list, router }
	local by_name = {}
	local names = {}

	for _, url in ipairs(urls) do
		by_name[url.name] = url
		table.insert(names, url.name)
	end
	table.sort(names)

	return {
		schema_version = 1,
		urls = urls,
		by_name = by_name,
		names = names,
		namespaces = { "admin", "blog" },
	}
end

--- Install a fixture as the cached URL data
--- @param files table<string, string>|nil
local function use_data(files)
	UrlData.clear()
	UrlData.set_instance(fixture(files))
end

--- Create a scratch Python buffer
--- @param lines string[]
--- @return number
local function python_buffer(lines)
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
	vim.bo[bufnr].filetype = "python"
	return bufnr
end

--- Create a scratch template buffer
--- @param lines string[]
--- @return number
local function template_buffer(lines)
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
	vim.bo[bufnr].filetype = "htmldjango"
	return bufnr
end

--- Create a real file on disk with enough lines for the cursor
--- @return string
local function temp_file()
	local path = vim.fn.tempname() .. ".py"
	local lines = {}
	for index = 1, 10 do
		lines[index] = "line " .. index
	end
	vim.fn.writefile(lines, path)
	return path
end

--- Create a real file with the given lines
--- @param lines string[]
--- @return string
local function temp_lines_file(lines)
	local path = vim.fn.tempname() .. ".py"
	vim.fn.writefile(lines, path)
	return path
end

--- Leave the buffer that a jump opened
--- @param bufnr number
local function leave(bufnr)
	local current = vim.api.nvim_get_current_buf()
	if current == bufnr then
		vim.cmd("enew")
	end
	if vim.api.nvim_buf_is_valid(bufnr) then
		vim.api.nvim_buf_delete(bufnr, { force = true })
	end
end

local function skip_without_parser()
	if not utils.has_treesitter_parser("python") then
		helpers.skip("the python parser is not installed")
	end
end

helpers.describe("url_navigate", function()
	helpers.it("normalizes typed URL names", function()
		helpers.eq("blog:post_detail", navigate.normalize(" ./blog:post_detail "))
		helpers.eq("blog:post_detail", navigate.normalize('"blog:post_detail"'))
		helpers.eq("blog:post_detail", navigate.normalize("'blog:post_detail'"))
		helpers.eq("", navigate.normalize(nil))
		helpers.eq("", navigate.normalize("  "))
	end)

	helpers.it("resolves a project URL", function()
		local result = navigate.resolve("blog:post_detail", UrlData.new(fixture()))

		helpers.eq(true, result.cached)
		helpers.eq(true, result.found)
		helpers.eq("blog:post_detail", result.name)
		helpers.eq("/tmp/project/blog/views.py", result.url.file)
		helpers.eq(5, result.url.line)
	end)

	helpers.it("resolves third-party URLs too", function()
		local result = navigate.resolve("admin:index", UrlData.new(fixture()))

		helpers.eq(true, result.found)
		helpers.eq(false, result.url.in_project)
	end)

	helpers.it("reports missing URLs from a warm cache", function()
		local result = navigate.resolve("blog:missing", UrlData.new(fixture()))

		helpers.eq(true, result.cached)
		helpers.eq(false, result.found)
		helpers.eq(nil, result.url)
	end)

	helpers.it("reports a cold cache", function()
		local original = fetcher.get_cached_data
		fetcher.get_cached_data = function()
			return {}
		end

		UrlData.clear()
		local result = navigate.resolve("blog:post_detail")
		fetcher.get_cached_data = original
		UrlData.clear()

		helpers.eq(false, result.cached)
		helpers.eq(false, result.found)
	end)

	helpers.it("targets the view by default", function()
		config.setup({})
		local result = navigate.resolve("blog:post_detail", UrlData.new(fixture()))
		local target = navigate.target(result)

		helpers.eq("view", target.target)
		helpers.eq("/tmp/project/blog/views.py", target.file)
		helpers.eq(5, target.line)
	end)

	helpers.it("targets the declaration when asked", function()
		config.setup({ urls = { goto_target = "pattern" } })
		local data = UrlData.new(fixture({ urlconf = "/tmp/project/blog/urls.py" }))
		local target = navigate.target(navigate.resolve("blog:post_detail", data))

		config.setup({})

		helpers.eq("pattern", target.target)
		helpers.eq("/tmp/project/blog/urls.py", target.file)
		helpers.eq(3, target.line)
	end)

	helpers.it("falls back to the view without a declaration", function()
		config.setup({ urls = { goto_target = "pattern" } })
		local data = UrlData.new(fixture())
		local target = navigate.target(navigate.resolve("blog:category-list", data))

		config.setup({})

		helpers.eq("view", target.target)
		helpers.eq("/tmp/project/blog/viewsets.py", target.file)
	end)

	helpers.it("reports URLs without a navigable target", function()
		local target = navigate.target({ name = "blog:lambda", url = { name = "blog:lambda" } })

		helpers.eq(nil, target)
	end)

	helpers.it("resolves the literal under the cursor in Python", function()
		skip_without_parser()
		use_data()
		local bufnr = python_buffer({ 'reverse("blog:post_detail")' })

		local detected = navigate.resolve_at(bufnr, 0, 12)
		vim.api.nvim_buf_delete(bufnr, { force = true })
		UrlData.clear()

		helpers.ok(detected ~= nil, "expected a detection")
		helpers.eq("blog:post_detail", detected.literal.name)
		helpers.eq("reverse", detected.literal.call)
		helpers.eq(true, detected.result.found)
	end)

	helpers.it("resolves the literal under the cursor in templates", function()
		use_data()
		local bufnr = template_buffer({ '{% url "blog:post_detail" %}' })

		local detected = navigate.resolve_at(bufnr, 0, 14)
		vim.api.nvim_buf_delete(bufnr, { force = true })
		UrlData.clear()

		helpers.ok(detected ~= nil, "expected a detection")
		helpers.eq("url", detected.literal.call)
		helpers.eq("blog:post_detail", detected.literal.name)
	end)

	helpers.it("ignores buffers without a URL literal", function()
		use_data()
		local bufnr = python_buffer({ "print('hello')" })

		local detected = navigate.resolve_at(bufnr, 0, 8)
		vim.api.nvim_buf_delete(bufnr, { force = true })
		UrlData.clear()

		helpers.eq(nil, detected)
	end)

	helpers.it("jumps to the view and places the cursor", function()
		local path = temp_file()
		use_data({ view = path })

		local bufnr = navigate.jump(navigate.resolve("blog:post_detail"))
		UrlData.clear()

		helpers.ok(bufnr ~= nil, "expected a buffer")
		helpers.eq(vim.fn.resolve(path), vim.fn.resolve(vim.api.nvim_buf_get_name(bufnr)))
		helpers.eq(5, vim.api.nvim_win_get_cursor(0)[1])

		leave(bufnr)
		vim.fn.delete(path)
	end)

	helpers.it("jumps to the declaration in pattern mode", function()
		local path = temp_file()
		config.setup({ urls = { goto_target = "pattern" } })
		use_data({ urlconf = path })

		local bufnr = navigate.jump(navigate.resolve("blog:post_detail"))
		UrlData.clear()
		config.setup({})

		helpers.ok(bufnr ~= nil, "expected a buffer")
		helpers.eq(vim.fn.resolve(path), vim.fn.resolve(vim.api.nvim_buf_get_name(bufnr)))
		helpers.eq(3, vim.api.nvim_win_get_cursor(0)[1])

		leave(bufnr)
		vim.fn.delete(path)
	end)

	helpers.it("refuses to jump to a missing file", function()
		local original = vim.notify
		vim.notify = function() end

		local bufnr = navigate.jump({
			name = "blog:post_detail",
			url = { name = "blog:post_detail", file = "/nonexistent/views.py", line = 1 },
		})

		vim.notify = original

		helpers.eq(nil, bufnr)
	end)

	helpers.it("jumps by name through the command entry point", function()
		local path = temp_file()
		use_data({ view = path })

		local result = navigate.goto_url({ name = "blog:post_detail" })
		UrlData.clear()

		helpers.ok(result ~= nil and result.found, "expected a resolution")
		helpers.eq(vim.fn.resolve(path), vim.fn.resolve(vim.api.nvim_buf_get_name(0)))

		leave(vim.api.nvim_get_current_buf())
		vim.fn.delete(path)
	end)

	helpers.it("returns false when the cursor is not on a literal", function()
		use_data()
		local bufnr = python_buffer({ "print('hello')" })
		vim.api.nvim_set_current_buf(bufnr)

		local result = navigate.goto_url()
		UrlData.clear()
		leave(bufnr)

		helpers.eq(false, result)
	end)

	helpers.it("keeps quiet about missing URLs when asked", function()
		use_data()

		local result = navigate.goto_url({ name = "blog:missing", silent = true })
		UrlData.clear()

		helpers.eq(false, result.found)
	end)

	helpers.it("resolves a path() declaration inside urls.py", function()
		local urlconf = temp_lines_file({
			"from django.urls import path",
			"urlpatterns = [",
			'    path("blog/<slug:slug>/", views.post_detail, name="post_detail"),',
			"]",
		})
		use_data({ urlconf = urlconf })

		vim.cmd("edit " .. vim.fn.fnameescape(urlconf))
		vim.bo.filetype = "python"
		local bufnr = vim.api.nvim_get_current_buf()
		local detected = navigate.resolve_at(bufnr, 2, 40)

		leave(bufnr)
		UrlData.clear()
		vim.fn.delete(urlconf)

		helpers.ok(detected ~= nil, "expected a detection")
		helpers.eq("declaration", detected.result.via)
		helpers.eq(true, detected.result.found)
		helpers.eq("blog:post_detail", detected.result.name)
	end)

	helpers.it("jumps from a path() declaration to the view", function()
		local view_path = temp_file()
		local urlconf = temp_lines_file({
			"from django.urls import path",
			"urlpatterns = [",
			'    path("blog/<slug:slug>/", views.post_detail, name="post_detail"),',
			"]",
		})
		use_data({ view = view_path, urlconf = urlconf })

		vim.cmd("edit " .. vim.fn.fnameescape(urlconf))
		vim.bo.filetype = "python"
		vim.api.nvim_win_set_cursor(0, { 3, 10 })

		local result = navigate.goto_url()
		local jumped_to = vim.api.nvim_buf_get_name(0)
		local cursor_line = vim.api.nvim_win_get_cursor(0)[1]

		leave(vim.api.nvim_get_current_buf())
		UrlData.clear()
		vim.fn.delete(view_path)
		vim.fn.delete(urlconf)

		helpers.ok(result ~= nil and result.found, "expected a resolution")
		helpers.eq(vim.fn.resolve(view_path), vim.fn.resolve(jumped_to))
		helpers.eq(5, cursor_line)
	end)

	helpers.it("resolves the declaration from a view definition", function()
		local view_path = temp_lines_file({
			"from django.shortcuts import render",
			"",
			"",
			"",
			"def post_detail(request, slug):",
			"    return render(request, 'blog/post_detail.html')",
			"",
			"def post_list(request):",
			"    return render(request, 'blog/post_list.html')",
		})
		local urlconf = temp_file()
		use_data({ view = view_path, urlconf = urlconf })

		vim.cmd("edit " .. vim.fn.fnameescape(view_path))
		vim.bo.filetype = "python"
		local bufnr = vim.api.nvim_get_current_buf()
		local detected = navigate.resolve_at(bufnr, 5, 4)
		local target = detected and navigate.target(detected.result)

		leave(bufnr)
		UrlData.clear()
		vim.fn.delete(view_path)
		vim.fn.delete(urlconf)

		helpers.ok(detected ~= nil, "expected a detection")
		helpers.eq("view", detected.result.via)
		helpers.eq(true, detected.result.found)
		helpers.eq("blog:post_detail", detected.result.name)
		helpers.eq("pattern", target.target)
		helpers.eq(vim.fn.resolve(urlconf), vim.fn.resolve(target.file))
		helpers.eq(3, target.line)
	end)

	helpers.it("reports unnamed declarations outside the index as no context", function()
		local urlconf = temp_lines_file({
			"from django.urls import path",
			"urlpatterns = [",
			'    path("blog/", views.post_list),',
			'    path("nowhere/", views.mystery),',
			"]",
		})
		use_data({ urlconf = urlconf })

		vim.cmd("edit " .. vim.fn.fnameescape(urlconf))
		vim.bo.filetype = "python"
		local bufnr = vim.api.nvim_get_current_buf()
		local detected = navigate.resolve_at(bufnr, 3, 10)

		leave(bufnr)
		UrlData.clear()
		vim.fn.delete(urlconf)

		helpers.eq(nil, detected)
	end)

	helpers.it("fetches once on a cold cache and then jumps", function()
		local path = temp_file()
		local payload = fixture({ view = path })

		local original_cached = fetcher.get_cached_data
		local original_refresh = fetcher.refresh_with_callback
		fetcher.get_cached_data = function()
			return {}
		end
		fetcher.refresh_with_callback = function(_, _, _, callback)
			callback(payload)
		end

		UrlData.clear()
		local bufnr = python_buffer({ 'reverse("blog:post_detail")' })
		vim.api.nvim_set_current_buf(bufnr)
		vim.api.nvim_win_set_cursor(0, { 1, 12 })

		local result = navigate.goto_url()

		fetcher.get_cached_data = original_cached
		fetcher.refresh_with_callback = original_refresh
		UrlData.clear()

		helpers.eq(nil, result)
		helpers.eq(vim.fn.resolve(path), vim.fn.resolve(vim.api.nvim_buf_get_name(0)))

		leave(vim.api.nvim_get_current_buf())
		vim.fn.delete(path)
	end)
end)
