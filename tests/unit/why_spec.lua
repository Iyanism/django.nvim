local helpers = require("helpers")
local config = require("django.config")
local ModelData = require("django.completions.core.model_data")
local why = require("django.why")
local utils = require("django.utils")

--- Minimal runtime schema
--- @return table
local function fixture()
	return {
		models = {
			Post = {
				app_label = "blog",
				module = "blog.models",
				pk = "id",
				fields = {
					id = { type = "AutoField", definition = "id = models.AutoField()" },
					title = { type = "CharField", definition = "title = models.CharField()" },
				},
			},
		},
		lookups = { base = { "exact" }, by_type = { CharField = { "icontains" } }, metadata = {} },
	}
end

--- Create a scratch buffer with python code
--- @param lines string[]
--- @return number
local function buffer(lines)
	local bufnr = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
	return bufnr
end

--- Skip the test when the Python parser is unavailable
local function skip_without_parser()
	if not utils.has_treesitter_parser("python") then
		helpers.skip("the python parser is not installed")
	end
end

--- Run collect() and return the joined report
--- @param opts table
--- @return string
local function report(opts)
	return table.concat(why.collect(opts), "\n")
end

helpers.describe("why", function()
	ModelData.set_instance(fixture())
	config.setup({})

	helpers.it("explains a resolved completion context and counts the items", function()
		skip_without_parser()
		local code = "Post.objects.filter(tit"
		local bufnr = buffer({ code })

		local text = report({ bufnr = bufnr, line = 0, col = #code })

		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.contains(text, "# django.nvim why")
		helpers.contains(text, "- model: `Post`")
		helpers.contains(text, "- method: `filter`")
		helpers.contains(text, "- source: `treesitter`")
		helpers.contains(text, "**treesitter**: Receiver resolved to Post")
		helpers.contains(text, "argument: `filter`")
		helpers.ok(text:find("%- items: [1-9]") ~= nil, "expected a positive completion count")
		helpers.contains(text, "- template: none")
		helpers.contains(text, "- URL: none")
		helpers.contains(text, "## Diagnostics")
		helpers.contains(text, "run `:DjangoDiagnostics` for the findings")
	end)

	helpers.it("honours a method override", function()
		skip_without_parser()
		local code = "Post.objects.filter(tit"
		local bufnr = buffer({ code })

		local text = report({ bufnr = bufnr, line = 0, col = #code, method = "values" })

		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.contains(text, "- method: `filter` (overridden)")
		helpers.contains(text, "argument: `values`")
	end)

	helpers.it("reports a missing context and stops", function()
		skip_without_parser()
		local bufnr = buffer({ "x = 1" })

		local text = report({ bufnr = bufnr, line = 0, col = #"x = 1" })

		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.contains(text, "- no ORM completion context at the cursor")
		helpers.contains(text, "**context**: No ORM call or manager attribute at the cursor")
		helpers.contains(text, "- skipped: nothing to complete at the cursor")
	end)

	helpers.it("reports an uncached schema without fetching it", function()
		skip_without_parser()
		local original = ModelData.get_instance
		local original_peek = ModelData.peek
		ModelData.get_instance = function()
			return nil
		end
		ModelData.peek = function()
			return nil
		end
		ModelData.clear()

		local code = "Post.objects.filter(tit"
		local bufnr = buffer({ code })
		local text = report({ bufnr = bufnr, line = 0, col = #code })

		ModelData.get_instance = original
		ModelData.peek = original_peek
		vim.api.nvim_buf_delete(bufnr, { force = true })

		helpers.contains(text, "model schema: not cached or incompatible")
		helpers.contains(text, "run `:DjangoCompletionsRefresh`")
		helpers.contains(text, "- skipped: the runtime schema is not cached")
	end)

	helpers.it("exposes the command entry point", function()
		helpers.eq("function", type(why.open))
	end)

	ModelData.clear()
	config.setup({})
end)
