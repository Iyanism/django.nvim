local helpers = require("helpers")
local utils = require("django.utils")
local context = require("django.templates.context")

--- Detect a context in a single line buffer
--- @param code string
--- @param col number|nil Cursor column (defaults to the end of the line)
--- @param filetype string|nil
--- @return table|nil
local function detect(code, col, filetype)
	filetype = filetype or "python"
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { code })
	return context.detect(bufnr, 0, col or #code, filetype)
end

local function skip_without_parser()
	if not utils.has_treesitter_parser("python") then
		helpers.skip("the python parser is not installed")
	end
end

helpers.describe("template_context", function()
	helpers.it("detects a render() template argument", function()
		skip_without_parser()
		local detected = detect('render(request, "blo')

		helpers.ok(detected ~= nil, "expected a context")
		helpers.eq("python", detected.kind)
		helpers.eq("render", detected.call)
		helpers.eq("blo", detected.prefix)
		helpers.eq('"', detected.quote)
		helpers.eq(17, detected.content_start)
		helpers.eq(nil, detected.content_end)
	end)

	helpers.it("detects single quoted paths with separators", function()
		skip_without_parser()
		local detected = detect("render(request, 'blog/post")

		helpers.ok(detected ~= nil, "expected a context")
		helpers.eq("blog/post", detected.prefix)
		helpers.eq("'", detected.quote)
	end)

	helpers.it("detects the other supported call sites", function()
		skip_without_parser()
		local cases = {
			{ 'render_to_string("blo', "render_to_string" },
			{ 'get_template("blo', "get_template" },
			{ 'TemplateResponse(request, "blo', "TemplateResponse" },
			{ 'SimpleTemplateResponse(request, "blo', "SimpleTemplateResponse" },
		}

		for _, case in ipairs(cases) do
			local detected = detect(case[1])
			helpers.ok(detected ~= nil, "expected a context for " .. case[1])
			helpers.eq(case[2], detected.call, case[1])
		end
	end)

	helpers.it("detects a string inside select_template()", function()
		skip_without_parser()
		local detected = detect('select_template(["blog/a", "blo')

		helpers.ok(detected ~= nil, "expected a context")
		helpers.eq("select_template", detected.call)
		helpers.eq("blo", detected.prefix)
	end)

	helpers.it("detects template_name keywords and assignments", function()
		skip_without_parser()
		local keyword = detect('render(request, template_name="blo')
		helpers.ok(keyword ~= nil, "expected a keyword context")
		helpers.eq("template_name", keyword.call)

		local attribute = detect('self.template_name = "blo')
		helpers.ok(attribute ~= nil, "expected an attribute assignment")
		helpers.eq("self.template_name", attribute.call)

		local plain = detect('template_name = "blo')
		helpers.ok(plain ~= nil, "expected an assignment")
		helpers.eq("template_name", plain.call)
	end)

	helpers.it("keeps the closing quote as the edit end", function()
		skip_without_parser()
		local detected = detect('render(request, "blog/post_list.html")', 26)

		helpers.ok(detected ~= nil, "expected a context")
		helpers.eq("blog/post", detected.prefix)
		helpers.eq(36, detected.content_end)
	end)

	helpers.it("ignores non template strings and call sites", function()
		skip_without_parser()
		local cases = {
			'render(request, "done")',
			'Post.objects.filter(title="x',
			'foo("blo',
			'render(request, 1, "blo',
			'render(request, f"blo',
		}

		for _, code in ipairs(cases) do
			helpers.eq(nil, detect(code), code)
		end
	end)

	helpers.it("allows an empty prefix right after the quote", function()
		skip_without_parser()
		local detected = detect('render(request, "')

		helpers.ok(detected ~= nil, "expected a context")
		helpers.eq("", detected.prefix)
	end)

	helpers.it("detects template tags", function()
		local extends = detect('{% extends "ba', nil, "htmldjango")
		helpers.ok(extends ~= nil, "expected extends")
		helpers.eq("template", extends.kind)
		helpers.eq("extends", extends.tag)
		helpers.eq("ba", extends.prefix)
		helpers.eq(12, extends.content_start)

		local include = detect("{% include 'blog/", nil, "htmldjango")
		helpers.ok(include ~= nil, "expected include")
		helpers.eq("blog/", include.prefix)
		helpers.eq("'", include.quote)

		local spaced = detect('{%- include "blo', nil, "html")
		helpers.ok(spaced ~= nil, "expected a trimmed tag")
		helpers.eq("include", spaced.tag)
	end)

	helpers.it("finds template tags later on the line", function()
		local detected = detect('<p>{% include "blo', nil, "htmldjango")

		helpers.ok(detected ~= nil, "expected a context")
		helpers.eq("blo", detected.prefix)
	end)

	helpers.it("keeps the closing quote of a template tag as the edit end", function()
		local detected = detect('{% extends "base.html" %}', 14, "htmldjango")

		helpers.ok(detected ~= nil, "expected a context")
		helpers.eq("ba", detected.prefix)
		helpers.eq(21, detected.content_end)
	end)

	helpers.it("ignores closed or unrelated template tags", function()
		local cases = {
			'{% extends "base.html" %}',
			"{% if user %}",
			"{% include variable %}",
			'{% include "a" with x="b',
		}

		for _, code in ipairs(cases) do
			helpers.eq(nil, detect(code, nil, "htmldjango"), code)
		end
	end)

	helpers.it("only scans known filetypes", function()
		helpers.eq(nil, detect('{% include "blo', nil, "text"))
		helpers.eq(nil, detect('{% include "blo', nil, "markdown"))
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

helpers.describe("template_context.string_at", function()
	helpers.it("returns the whole Python literal and its range", function()
		skip_without_parser()
		local literal = string_at({ 'render(request, "blog/post_list.html")' }, 0, 20)

		helpers.ok(literal ~= nil, "expected a literal")
		helpers.eq("python", literal.kind)
		helpers.eq("render", literal.call)
		helpers.eq("blog/post_list.html", literal.name)
		helpers.eq(0, literal.start_row)
		helpers.eq(17, literal.start_col)
		helpers.eq(0, literal.end_row)
		helpers.eq(36, literal.end_col)
	end)

	helpers.it("accepts the cursor on either quote", function()
		skip_without_parser()
		local code = { 'render(request, "blog/post_list.html")' }

		helpers.eq("blog/post_list.html", string_at(code, 0, 16).name)
		helpers.eq("blog/post_list.html", string_at(code, 0, 36).name)
	end)

	helpers.it("returns nil just outside the literal", function()
		skip_without_parser()
		local code = { 'render(request, "blog/post_list.html")' }

		helpers.eq(nil, string_at(code, 0, 15))
		helpers.eq(nil, string_at(code, 0, 37))
	end)

	helpers.it("resolves multi-line calls", function()
		skip_without_parser()
		local literal = string_at({
			"render(",
			"    request,",
			'    "blog/post_list.html",',
			")",
		}, 2, 10)

		helpers.ok(literal ~= nil, "expected a literal")
		helpers.eq("render", literal.call)
		helpers.eq("blog/post_list.html", literal.name)
		helpers.eq(2, literal.start_row)
		helpers.eq(5, literal.start_col)
		helpers.eq(2, literal.end_row)
		helpers.eq(24, literal.end_col)
	end)

	helpers.it("resolves template_name assignments", function()
		skip_without_parser()
		local literal = string_at({ 'self.template_name = "blog/post_list.html"' }, 0, 30)

		helpers.ok(literal ~= nil, "expected a literal")
		helpers.eq("self.template_name", literal.call)
	end)

	helpers.it("ignores f-strings, incomplete literals and other strings", function()
		skip_without_parser()
		helpers.eq(nil, string_at({ 'render(request, f"blog/post_list.html")' }, 0, 20))
		helpers.eq(nil, string_at({ 'render(request, "blog/post' }, 0, 20))
		helpers.eq(nil, string_at({ 'Post.objects.filter(title="post_list")' }, 0, 30))
		helpers.eq(nil, string_at({ 'render(request, 1, "post_list")' }, 0, 21))
	end)

	helpers.it("returns template tag literals with the cursor inside", function()
		local literal = string_at({ '{% extends "base.html" %}' }, 0, 14, "htmldjango")

		helpers.ok(literal ~= nil, "expected a literal")
		helpers.eq("template", literal.kind)
		helpers.eq("extends", literal.call)
		helpers.eq("base.html", literal.name)
		helpers.eq(0, literal.start_row)
		helpers.eq(12, literal.start_col)
		helpers.eq(0, literal.end_row)
		helpers.eq(21, literal.end_col)
	end)

	helpers.it("accepts template tag quotes and rejects the rest of the tag", function()
		helpers.eq("base.html", string_at({ '{% extends "base.html" %}' }, 0, 11, "htmldjango").name)
		helpers.eq("base.html", string_at({ '{% extends "base.html" %}' }, 0, 21, "htmldjango").name)
		helpers.eq(nil, string_at({ '{% extends "base.html" %}' }, 0, 5, "htmldjango"))
		helpers.eq(nil, string_at({ "{% include template %}" }, 0, 14, "htmldjango"))
	end)

	helpers.it("finds the tag when another tag precedes it", function()
		local literal = string_at({ '<p>{% if x %}{% include "blog/post_list.html" %}</p>' }, 0, 30, "html")

		helpers.ok(literal ~= nil, "expected a literal")
		helpers.eq("include", literal.call)
		helpers.eq("blog/post_list.html", literal.name)
	end)

	helpers.it("does not read a quoted argument outside the tag", function()
		helpers.eq(nil, string_at({ '{% include variable %} "blog/post_list.html"' }, 0, 26, "htmldjango"))
	end)

	helpers.it("only scans known filetypes", function()
		helpers.eq(nil, string_at({ '{% include "base.html" %}' }, 0, 14, "text"))
	end)
end)
