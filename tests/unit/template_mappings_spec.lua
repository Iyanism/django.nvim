local helpers = require("helpers")
local config = require("django.config")
local templates = require("django.templates")

--- Find the buffer-local gd mapping
--- @param bufnr number
--- @return table|nil
local function gd_mapping(bufnr)
	for _, map in ipairs(vim.api.nvim_buf_get_keymap(bufnr, "n")) do
		if map.lhs == "gd" then
			return map
		end
	end

	return nil
end

--- Create a scratch buffer with a filetype
--- @param filetype string
--- @param name string|nil
--- @return number
local function buffer(filetype, name)
	local bufnr = vim.api.nvim_create_buf(false, true)
	if name then
		vim.api.nvim_buf_set_name(bufnr, name)
	end
	vim.bo[bufnr].filetype = filetype
	return bufnr
end

--- Restore the default configuration and mappings
local function reset()
	config.setup({})
	templates.setup()
end

helpers.describe("template_mappings", function()
	helpers.it("maps gd in Django template buffers", function()
		reset()
		local bufnr = buffer("htmldjango")

		local map = gd_mapping(bufnr)
		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.ok(map ~= nil, "expected a gd mapping")
		helpers.eq(templates.MAPPING_DESC, map.desc)
	end)

	helpers.it("maps gd in html files under templates", function()
		reset()
		local bufnr = buffer("html", vim.fn.tempname() .. "/templates/post_list.html")

		local map = gd_mapping(bufnr)
		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.ok(map ~= nil, "expected a gd mapping")
	end)

	helpers.it("leaves html files outside templates alone", function()
		reset()
		local bufnr = buffer("html", vim.fn.tempname() .. "/index.html")

		local map = gd_mapping(bufnr)
		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.eq(nil, map)
	end)

	helpers.it("leaves other filetypes alone", function()
		reset()
		local bufnr = buffer("python", vim.fn.tempname() .. "/views.py")

		local map = gd_mapping(bufnr)
		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.eq(nil, map)
	end)

	helpers.it("does not override an existing gd", function()
		reset()
		local bufnr = vim.api.nvim_create_buf(false, true)
		vim.keymap.set("n", "gd", function() end, { buffer = bufnr, desc = "custom gd" })
		vim.bo[bufnr].filetype = "htmldjango"

		local map = gd_mapping(bufnr)
		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.ok(map ~= nil, "expected the existing gd mapping")
		helpers.eq("custom gd", map.desc)
	end)

	helpers.it("honours templates.goto_definition = false", function()
		config.setup({ templates = { goto_definition = false }, urls = { goto_definition = false } })
		templates.setup()

		local bufnr = buffer("htmldjango")
		local map = gd_mapping(bufnr)
		vim.api.nvim_buf_delete(bufnr, { force = true })

		reset()

		helpers.eq(nil, map)
	end)

	helpers.it("keeps gd for URLs when template gd is off", function()
		config.setup({ templates = { goto_definition = false } })
		templates.setup()

		local bufnr = buffer("htmldjango")
		local map = gd_mapping(bufnr)
		vim.api.nvim_buf_delete(bufnr, { force = true })

		reset()

		helpers.ok(map ~= nil, "expected a gd mapping")
		helpers.eq(templates.MAPPING_DESC, map.desc)
	end)

	helpers.it("removes its mapping when disabled later", function()
		reset()
		local bufnr = buffer("htmldjango")
		helpers.ok(gd_mapping(bufnr) ~= nil, "expected the mapping first")

		config.setup({ templates = { goto_definition = false }, urls = { goto_definition = false } })
		templates.setup()

		local map = gd_mapping(bufnr)
		vim.api.nvim_buf_delete(bufnr, { force = true })

		reset()

		helpers.eq(nil, map)
	end)

	helpers.it("navigates a {% url %} tag to its view", function()
		reset()
		local UrlData = require("django.urls.data")
		local path = vim.fn.tempname() .. ".py"
		vim.fn.writefile({ "line 1", "line 2", "line 3", "line 4", "line 5" }, path)

		local url = {
			name = "blog:post_detail",
			short_name = "post_detail",
			namespace = "blog",
			pattern = "blog/post/<slug:slug>/",
			params = { "slug" },
			view = "project.blog.views.post_detail",
			file = path,
			line = 5,
			pos = { 5, 0 },
			kind = "function",
			urlconf = "project.blog.urls",
			methods = {},
			in_project = true,
		}

		UrlData.clear()
		UrlData.set_instance({
			schema_version = 1,
			urls = { url },
			by_name = { ["blog:post_detail"] = url },
			names = { "blog:post_detail" },
			namespaces = { "blog" },
		})

		local bufnr = vim.api.nvim_create_buf(false, true)
		vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { '{% url "blog:post_detail" %}' })
		vim.bo[bufnr].filetype = "htmldjango"
		vim.api.nvim_set_current_buf(bufnr)
		vim.api.nvim_win_set_cursor(0, { 1, 14 })

		templates.__goto_definition()

		local jumped = vim.api.nvim_get_current_buf()
		local cursor = vim.api.nvim_win_get_cursor(0)

		UrlData.clear()
		if jumped ~= bufnr then
			vim.cmd("enew")
		end
		if vim.api.nvim_buf_is_valid(jumped) then
			vim.api.nvim_buf_delete(jumped, { force = true })
		end
		if vim.api.nvim_buf_is_valid(bufnr) then
			vim.api.nvim_buf_delete(bufnr, { force = true })
		end
		vim.fn.delete(path)

		helpers.eq(5, cursor[1])
	end)

	helpers.it("falls back to the built-in gd off a template literal", function()
		reset()
		local bufnr = vim.api.nvim_create_buf(false, true)
		vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "target = 1", "print(target)" })
		vim.api.nvim_set_current_buf(bufnr)
		vim.api.nvim_win_set_cursor(0, { 2, 8 })

		templates.__goto_definition()

		local cursor = vim.api.nvim_win_get_cursor(0)
		vim.cmd("enew")
		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.eq(1, cursor[1])
	end)
end)
