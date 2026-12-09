local helpers = require("helpers")
local utils = require("django.utils")
local context = require("django.urls.context")

--- Create a buffer with the given lines
--- @param lines string[]
--- @param filetype string|nil
--- @return number
local function buffer(lines, filetype)
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
	vim.bo[bufnr].filetype = filetype or "python"
	return bufnr
end

--- Detect a URL name in a single line buffer
--- @param code string
--- @param col number|nil Cursor column (defaults to the end of the line)
--- @param filetype string|nil
--- @return table|nil
local function detect(code, col, filetype)
	filetype = filetype or "python"
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { code })
	local detected = context.detect(bufnr, 0, col or #code, filetype)
	vim.api.nvim_buf_delete(bufnr, { force = true })
	return detected
end

local function skip_without_parser()
	if not utils.has_treesitter_parser("python") then
		helpers.skip("the python parser is not installed")
	end
end

helpers.describe("url_context", function()
	helpers.it("detects reverse() and reverse_lazy()", function()
		skip_without_parser()
		local reverse = detect('reverse("blog:po')

		helpers.ok(reverse ~= nil, "expected a context")
		helpers.eq("python", reverse.kind)
		helpers.eq("reverse", reverse.call)
		helpers.eq("blog:po", reverse.prefix)
		helpers.eq('"', reverse.quote)

		local lazy = detect('reverse_lazy("blog:po')
		helpers.ok(lazy ~= nil, "expected a context")
		helpers.eq("reverse_lazy", lazy.call)
	end)

	helpers.it("detects redirect() and viewname keywords", function()
		skip_without_parser()
		local redirect = detect('redirect("blog:po')
		helpers.ok(redirect ~= nil, "expected a context")
		helpers.eq("redirect", redirect.call)

		local keyword = detect('reverse(viewname="blog:po')
		helpers.ok(keyword ~= nil, "expected a keyword context")
		helpers.eq("viewname", keyword.call)
	end)

	helpers.it("keeps the closing quote as the edit end", function()
		skip_without_parser()
		local detected = detect('reverse("blog:post_detail")', 16)

		helpers.ok(detected ~= nil, "expected a context")
		helpers.eq("blog:po", detected.prefix)
		helpers.eq(25, detected.content_end)
	end)

	helpers.it("ignores template calls and unrelated strings", function()
		skip_without_parser()
		local cases = {
			'render(request, "blo',
			'get_template("blo',
			'foo("blo',
			'reverse(1, "blo',
			'reverse(f"blo',
			'reverse("blog:post_detail")',
		}

		for _, code in ipairs(cases) do
			helpers.eq(nil, detect(code), code)
		end
	end)

	helpers.it("detects {% url %} tags", function()
		local detected = detect('{% url "blog:po', nil, "htmldjango")

		helpers.ok(detected ~= nil, "expected a context")
		helpers.eq("template", detected.kind)
		helpers.eq("url", detected.tag)
		helpers.eq("blog:po", detected.prefix)
		helpers.eq(8, detected.content_start)
	end)

	helpers.it("ignores template path tags", function()
		helpers.eq(nil, detect('{% extends "ba', nil, "htmldjango"))
		helpers.eq(nil, detect("{% include 'blog/", nil, "htmldjango"))
	end)

	helpers.it("only scans known filetypes", function()
		helpers.eq(nil, detect('{% url "blog:po', nil, "text"))
	end)

	helpers.it("finds a path() declaration with its name", function()
		local bufnr = buffer({
			"urlpatterns = [",
			'    path("blog/<slug:slug>/", views.post_detail, name="post_detail"),',
			"]",
		})

		local detected = context.declaration_at(bufnr, 1, 20)

		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.ok(detected ~= nil, "expected a declaration")
		helpers.eq("post_detail", detected.name)
		helpers.eq(2, detected.line)
		helpers.eq(2, detected.end_line)
	end)

	helpers.it("finds a declaration from the name= line of a multi-line call", function()
		local bufnr = buffer({
			"urlpatterns = [",
			"    path(",
			'        "blog/<slug:slug>/",',
			"        views.post_detail,",
			'        name="post_detail",',
			"    ),",
			"]",
		})

		local detected = context.declaration_at(bufnr, 4, 12)

		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.ok(detected ~= nil, "expected a declaration")
		helpers.eq("post_detail", detected.name)
		helpers.eq(2, detected.line)
		helpers.eq(6, detected.end_line)
	end)

	helpers.it("reports unnamed declarations without a name", function()
		local bufnr = buffer({
			"urlpatterns = [",
			'    path("", views.post_list),',
			'    path("blog/", include("blog.urls")),',
			"]",
		})

		local detected = context.declaration_at(bufnr, 2, 10)

		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.ok(detected ~= nil, "expected a declaration")
		helpers.eq(nil, detected.name)
		helpers.eq(3, detected.line)
	end)

	helpers.it("ignores positions outside any declaration", function()
		local bufnr = buffer({
			"urlpatterns = [",
			'    path("blog/", include("blog.urls")),',
			"]",
			"print('done')",
		})

		helpers.eq(nil, context.declaration_at(bufnr, 3, 4))
		helpers.eq(nil, context.declaration_at(bufnr, 0, 2))

		vim.api.nvim_buf_delete(bufnr, { force = true })
	end)

	helpers.it("only scans Python buffers for declarations", function()
		local bufnr = buffer({ 'path("blog/", views.list, name="post_list")' }, "html")

		helpers.eq(nil, context.declaration_at(bufnr, 0, 10))

		vim.api.nvim_buf_delete(bufnr, { force = true })
	end)
end)

--- Find a complete literal in a buffer
--- @param lines string[]
--- @param row number
--- @param col number
--- @param filetype string|nil
--- @return table|nil
local function string_at(lines, row, col, filetype)
	filetype = filetype or "python"
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
	local literal = context.string_at(bufnr, row, col, filetype)
	vim.api.nvim_buf_delete(bufnr, { force = true })
	return literal
end

helpers.describe("url_context.string_at", function()
	helpers.it("returns the whole Python literal and its range", function()
		skip_without_parser()
		local literal = string_at({ 'reverse("blog:post_detail")' }, 0, 12)

		helpers.ok(literal ~= nil, "expected a literal")
		helpers.eq("python", literal.kind)
		helpers.eq("reverse", literal.call)
		helpers.eq("blog:post_detail", literal.name)
		helpers.eq(0, literal.start_row)
		helpers.eq(9, literal.start_col)
		helpers.eq(0, literal.end_row)
		helpers.eq(25, literal.end_col)
	end)

	helpers.it("resolves multi-line reverse() calls", function()
		skip_without_parser()
		local literal = string_at({
			"reverse(",
			'    "blog:post_detail",',
			")",
		}, 1, 10)

		helpers.ok(literal ~= nil, "expected a literal")
		helpers.eq("reverse", literal.call)
		helpers.eq("blog:post_detail", literal.name)
	end)

	helpers.it("returns nil for template calls and incomplete literals", function()
		skip_without_parser()
		helpers.eq(nil, string_at({ 'render(request, "blog/post_list.html")' }, 0, 20))
		helpers.eq(nil, string_at({ 'reverse("blog:post' }, 0, 15))
	end)

	helpers.it("returns {% url %} tag literals with the cursor inside", function()
		local literal = string_at({ '{% url "blog:post_detail" %}' }, 0, 14, "htmldjango")

		helpers.ok(literal ~= nil, "expected a literal")
		helpers.eq("template", literal.kind)
		helpers.eq("url", literal.call)
		helpers.eq("blog:post_detail", literal.name)
		helpers.eq(0, literal.start_row)
		helpers.eq(8, literal.start_col)
		helpers.eq(0, literal.end_row)
		helpers.eq(24, literal.end_col)
	end)

	helpers.it("ignores template path tags", function()
		helpers.eq(nil, string_at({ '{% extends "base.html" %}' }, 0, 14, "htmldjango"))
		helpers.eq(nil, string_at({ '{% include "base.html" %}' }, 0, 14, "htmldjango"))
	end)

	helpers.it("only scans known filetypes", function()
		helpers.eq(nil, string_at({ '{% url "blog:post_detail" %}' }, 0, 14, "text"))
	end)
end)
