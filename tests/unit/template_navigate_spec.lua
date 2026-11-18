local helpers = require("helpers")
local fetcher = require("django.fetcher")
local TemplateData = require("django.templates.data")
local navigate = require("django.templates.navigate")

--- Build a template entry
--- @param name string
--- @param app string|nil
--- @param source string
--- @param in_project boolean
--- @param file string|nil
--- @return table
local function entry(name, app, source, in_project, file)
	return {
		name = name,
		file = file or ("/tmp/templates/" .. name),
		app = app,
		source = source,
		in_project = in_project,
	}
end

--- Template fixture with project and third-party templates
--- @param files table<string, string>|nil Per-name file overrides
--- @return table
local function fixture(files)
	files = files or {}

	local templates = {
		entry("base.html", nil, "filesystem", true, files["base.html"]),
		entry("blog/post_list.html", "blog", "app", true, files["blog/post_list.html"]),
		entry("admin/404.html", "admin", "app", false, files["admin/404.html"]),
	}
	local by_name = {}
	local names = {}

	for _, template in ipairs(templates) do
		by_name[template.name] = template
		table.insert(names, template.name)
	end
	table.sort(names)

	return {
		schema_version = 1,
		templates = templates,
		by_name = by_name,
		names = names,
		dirs = {
			{ path = "/tmp/templates", app = nil, source = "filesystem", in_project = true },
		},
	}
end

--- Install a fixture as the cached template data
--- @param files table<string, string>|nil
local function use_data(files)
	TemplateData.clear()
	TemplateData.set_instance(fixture(files))
end

--- Create a scratch python buffer
--- @param lines string[]
--- @return number
local function python_buffer(lines)
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
	vim.bo[bufnr].filetype = "python"
	return bufnr
end

--- Create a real template file on disk
--- @return string
local function temp_template()
	local path = vim.fn.tempname() .. ".html"
	vim.fn.writefile({ "<h1>template</h1>" }, path)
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

helpers.describe("template_navigate", function()
	helpers.it("normalizes typed template names", function()
		helpers.eq("blog/post_list.html", navigate.normalize(" ./blog/post_list.html "))
		helpers.eq("base.html", navigate.normalize("/base.html"))
		helpers.eq("base.html", navigate.normalize("base.html"))
		helpers.eq("", navigate.normalize(nil))
		helpers.eq("", navigate.normalize("  "))
	end)

	helpers.it("resolves a project template", function()
		local data = TemplateData.new(fixture())
		local result = navigate.resolve("./blog/post_list.html", data)

		helpers.eq(true, result.cached)
		helpers.eq(true, result.found)
		helpers.eq("blog/post_list.html", result.name)
		helpers.eq("/tmp/templates/blog/post_list.html", result.file)
		helpers.eq("blog", result.template.app)
	end)

	helpers.it("resolves third-party templates too", function()
		local result = navigate.resolve("admin/404.html", TemplateData.new(fixture()))

		helpers.eq(true, result.found)
		helpers.eq("/tmp/templates/admin/404.html", result.file)
		helpers.eq(false, result.template.in_project)
	end)

	helpers.it("reports missing templates from a warm cache", function()
		local result = navigate.resolve("missing.html", TemplateData.new(fixture()))

		helpers.eq(true, result.cached)
		helpers.eq(false, result.found)
		helpers.eq(nil, result.file)
	end)

	helpers.it("reports a cold cache", function()
		local original = fetcher.get_cached_data
		fetcher.get_cached_data = function()
			return {}
		end

		TemplateData.clear()
		local result = navigate.resolve("base.html")
		fetcher.get_cached_data = original
		TemplateData.clear()

		helpers.eq(false, result.cached)
		helpers.eq(false, result.found)
	end)

	helpers.it("resolves the literal under the cursor", function()
		use_data()
		local bufnr = python_buffer({
			"render(",
			"    request,",
			'    "blog/post_list.html",',
			")",
		})

		local detected = navigate.resolve_at(bufnr, 2, 10)
		vim.api.nvim_buf_delete(bufnr, { force = true })
		TemplateData.clear()

		helpers.ok(detected ~= nil, "expected a detection")
		helpers.eq("blog/post_list.html", detected.literal.name)
		helpers.eq("render", detected.literal.call)
		helpers.eq(true, detected.result.found)
		helpers.eq("/tmp/templates/blog/post_list.html", detected.result.file)
	end)

	helpers.it("ignores buffers without a template literal", function()
		use_data()
		local bufnr = python_buffer({ "print('hello')" })

		local detected = navigate.resolve_at(bufnr, 0, 8)
		vim.api.nvim_buf_delete(bufnr, { force = true })
		TemplateData.clear()

		helpers.eq(nil, detected)
	end)

	helpers.it("jumps to a template in the current window", function()
		local path = temp_template()
		local bufnr = navigate.jump({ name = "base.html", file = path })

		helpers.ok(bufnr ~= nil, "expected a buffer")
		helpers.eq(vim.fn.resolve(path), vim.fn.resolve(vim.api.nvim_buf_get_name(bufnr)))

		leave(bufnr)
		vim.fn.delete(path)
	end)

	helpers.it("refuses to jump to a missing file", function()
		helpers.eq(nil, navigate.jump({ name = "base.html", file = "/nonexistent/base.html" }))
	end)

	helpers.it("jumps by name through the command entry point", function()
		local path = temp_template()
		use_data({ ["base.html"] = path })

		local result = navigate.goto_template({ name = "base.html" })
		TemplateData.clear()

		helpers.ok(result ~= nil and result.found, "expected a resolution")
		helpers.eq(vim.fn.resolve(path), vim.fn.resolve(vim.api.nvim_buf_get_name(0)))

		leave(vim.api.nvim_get_current_buf())
		vim.fn.delete(path)
	end)

	helpers.it("returns false when the cursor is not on a literal", function()
		use_data()
		local bufnr = python_buffer({ "print('hello')" })
		vim.api.nvim_set_current_buf(bufnr)

		local result = navigate.goto_template()
		TemplateData.clear()
		leave(bufnr)

		helpers.eq(false, result)
	end)

	helpers.it("keeps quiet about missing templates when asked", function()
		use_data()

		local result = navigate.goto_template({ name = "missing.html", silent = true })
		TemplateData.clear()

		helpers.eq(false, result.found)
	end)

	helpers.it("fetches once on a cold cache and then jumps", function()
		local path = temp_template()
		local payload = fixture({ ["base.html"] = path })

		local original_cached = fetcher.get_cached_data
		local original_refresh = fetcher.refresh_with_callback
		fetcher.get_cached_data = function()
			return {}
		end
		fetcher.refresh_with_callback = function(_, _, _, callback)
			callback(payload)
		end

		TemplateData.clear()
		local bufnr = python_buffer({ 'render(request, "base.html")' })
		vim.api.nvim_set_current_buf(bufnr)
		vim.api.nvim_win_set_cursor(0, { 1, 20 })

		local result = navigate.goto_template()

		fetcher.get_cached_data = original_cached
		fetcher.refresh_with_callback = original_refresh
		TemplateData.clear()

		helpers.eq(nil, result)
		helpers.eq(vim.fn.resolve(path), vim.fn.resolve(vim.api.nvim_buf_get_name(0)))

		leave(vim.api.nvim_get_current_buf())
		vim.fn.delete(path)
	end)
end)
