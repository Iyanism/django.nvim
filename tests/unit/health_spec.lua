local helpers = require("helpers")
local health = require("django.health")
local config = require("django.config")

local this_file = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(this_file, ":p:h:h:h")

--- Build a name -> item lookup
--- @param items DjangoHealthItem[]
--- @return table<string, DjangoHealthItem>
local function index_by_name(items)
	local by_name = {}
	for _, item in ipairs(items) do
		by_name[item.name] = item
	end
	return by_name
end

helpers.describe("health", function()
	helpers.it("inspect() returns well-formed items inside a project", function()
		config.setup({})
		helpers.with_cwd(root, function()
			local items = health.inspect()
			helpers.ok(#items > 0, "expected at least one item")

			for _, item in ipairs(items) do
				helpers.ok(type(item.name) == "string", "item.name")
				helpers.ok(type(item.status) == "string", "item.status")
				helpers.ok(type(item.message) == "string", "item.message")
			end

			local by_name = index_by_name(items)
			helpers.eq("ok", by_name.project_root.status)
			helpers.eq(root, by_name.project_root.message)
			helpers.ok(by_name.interpreter ~= nil, "interpreter item")
			helpers.ok(by_name.completion_ready ~= nil, "completion_ready item")
		end)
	end)

	helpers.it("inspect() reports a missing project root", function()
		config.setup({})
		helpers.with_cwd("/tmp", function()
			local by_name = index_by_name(health.inspect())
			helpers.eq("error", by_name.project_root.status)
			helpers.eq("error", by_name.completion_ready.status)
		end)
	end)

	helpers.it("inspect() includes one item per cache", function()
		config.setup({})
		helpers.with_cwd(root, function()
			local by_name = index_by_name(health.inspect())
			for _, cache_name in ipairs(health.CACHE_NAMES) do
				helpers.ok(by_name["cache:" .. cache_name] ~= nil, "missing cache item " .. cache_name)
			end
			helpers.ok(by_name.templates ~= nil, "missing the templates item")
			helpers.ok(by_name.urls ~= nil, "missing the urls item")
			helpers.ok(by_name.annotations_views ~= nil, "missing the annotations item")
		end)
	end)

	helpers.it("__templates_item reports the disabled state", function()
		config.setup({ templates = { enabled = false } })

		local item = health.__templates_item()

		config.setup({})

		helpers.eq("info", item.status)
		helpers.contains(item.message, "disabled")
	end)

	helpers.it("__templates_item counts cached templates", function()
		local TemplateData = require("django.templates.data")
		local original = TemplateData.peek
		TemplateData.peek = function()
			return TemplateData.new({
				schema_version = 1,
				templates = {
					{ name = "base.html", file = "/tmp/base.html", source = "filesystem", in_project = true },
					{ name = "admin/404.html", file = "/tmp/404.html", app = "admin", source = "app", in_project = false },
				},
				by_name = {},
				names = {},
				dirs = { { path = "/tmp/templates", source = "filesystem", in_project = true } },
			})
		end

		local item = health.__templates_item()
		TemplateData.peek = original

		helpers.eq("ok", item.status)
		helpers.contains(item.message, "2 template(s)")
		helpers.contains(item.message, "1 in project")
		helpers.contains(item.message, "1 dir(s)")
	end)

	helpers.it("__urls_item reports the disabled state", function()
		config.setup({ urls = { enabled = false } })

		local item = health.__urls_item()

		config.setup({})

		helpers.eq("info", item.status)
		helpers.contains(item.message, "disabled")
	end)

	helpers.it("__urls_item counts cached URL names", function()
		local UrlData = require("django.urls.data")
		local original = UrlData.peek
		UrlData.peek = function()
			return UrlData.new({
				schema_version = 1,
				urls = {
					{ name = "blog:post_list", namespace = "blog", in_project = true },
					{ name = "admin:index", namespace = "admin", in_project = false },
				},
				by_name = {},
				names = {},
				namespaces = { "admin", "blog" },
			})
		end

		local item = health.__urls_item()
		UrlData.peek = original

		helpers.eq("ok", item.status)
		helpers.contains(item.message, "2 URL name(s)")
		helpers.contains(item.message, "1 in project")
		helpers.contains(item.message, "2 namespace(s)")
	end)

	helpers.it("__urls_item asks for a refresh when nothing is cached", function()
		local UrlData = require("django.urls.data")
		local original = UrlData.peek
		UrlData.peek = function()
			return nil
		end

		local item = health.__urls_item()
		UrlData.peek = original

		helpers.eq("warn", item.status)
		helpers.contains(item.hint, ":DjangoUrlsRefresh")
	end)

	helpers.it("__annotations_item reports the disabled state", function()
		config.setup({ annotations = { views = { enabled = false } } })

		local item = health.__annotations_item()
		config.setup({})

		helpers.eq("info", item.status)
		helpers.contains(item.message, "disabled")
	end)

	helpers.it("__annotations_item reports the names setting", function()
		config.setup({ annotations = { views = { show_names = true } } })

		local item = health.__annotations_item()
		config.setup({})

		helpers.eq("ok", item.status)
		helpers.contains(item.message, "names shown")
	end)

	helpers.it("render() emits one line per item and includes hints", function()
		local items = {
			{ name = "project_root", status = "ok", message = "/tmp/project", hint = "should be hidden" },
			{ name = "ty", status = "warn", message = "not found", hint = "uv tool install ty" },
		}

		local lines = health.render(items)
		local text = table.concat(lines, "\n")

		helpers.eq("# django.nvim health", lines[1])
		helpers.contains(text, "**project_root**: /tmp/project")
		helpers.contains(text, "hint: uv tool install ty")
		helpers.ok(not text:find("should be hidden", 1, true), "ok items must not render hints")
	end)

	helpers.it("exposes the checkhealth entry point", function()
		helpers.eq("function", type(health.check))
	end)

	helpers.it("__run_probe_sync respects the timeout", function()
		if vim.fn.executable("sh") == 0 then
			helpers.skip("sh is not available")
		end

		local started = vim.uv.hrtime()
		local result, incomplete = health.__run_probe_sync({ "sh", "-c", "sleep 5" }, 100)
		local elapsed_ms = (vim.uv.hrtime() - started) / 1e6

		helpers.ok(elapsed_ms < 3000, string.format("probe should abort quickly, took %.0fms", elapsed_ms))
		helpers.ok(not incomplete, "callback should fire after the timeout kill")
		helpers.ok(result == nil or result.code ~= 0, "expected a failed probe result")
	end)

	helpers.it("__first_line skips blank lines", function()
		helpers.eq(nil, health.__first_line(nil))
		helpers.eq(nil, health.__first_line("\n   \n"))
		helpers.eq("Django 5.2.8", health.__first_line("\nDjango 5.2.8\n"))
	end)

	helpers.it("__format_age renders compact ages", function()
		helpers.eq("30s", health.__format_age(30))
		helpers.eq("5m", health.__format_age(300))
		helpers.eq("2h", health.__format_age(7200))
		helpers.eq("3d", health.__format_age(259200))
	end)

	helpers.it("__probe_item maps results to statuses", function()
		local ok_item = health.__probe_item("django", { code = 0, stdout = "5.2.8\n", stderr = "" }, function(version)
			return "Django " .. version
		end, "hint")
		helpers.eq("ok", ok_item.status)
		helpers.eq("Django 5.2.8", ok_item.message)

		local timeout_item = health.__probe_item("django", { code = 124, stdout = "", stderr = "" }, function()
			return ""
		end, "hint")
		helpers.eq("warn", timeout_item.status)
		helpers.eq("probe timed out", timeout_item.message)

		local error_item = health.__probe_item(
			"django",
			{ code = 1, stdout = "", stderr = "ModuleNotFoundError: No module named 'django'" },
			function()
				return ""
			end,
			"hint"
		)
		helpers.eq("error", error_item.status)
		helpers.contains(error_item.message, "ModuleNotFoundError")
		helpers.eq("hint", error_item.hint)

		local missing_item = health.__probe_item("django", nil, function()
			return ""
		end, "hint")
		helpers.eq("warn", missing_item.status)
	end)

	helpers.it("__django_probe_item records the probed version", function()
		config.setup({})
		local status = require("django.status")
		status.reset()
		local temp = vim.fn.tempname()
		vim.fn.mkdir(temp, "p")
		vim.fn.writefile({ "# manage" }, temp .. "/manage.py")

		local item = health.__django_probe_item({ code = 0, stdout = "5.2.8\n", stderr = "" }, temp)
		local version = status.state(temp).django_version
		local failed = health.__django_probe_item({ code = 1, stdout = "", stderr = "boom" }, temp)
		local kept = status.state(temp).django_version

		vim.fn.delete(temp, "rf")
		status.reset()

		helpers.eq("ok", item.status)
		helpers.eq("5.2.8", version)
		helpers.eq("error", failed.status)
		helpers.eq("5.2.8", kept)
	end)

	helpers.it("reports optional stub packages", function()
		local installed = health.__stub_probe_item("django_stubs", "django-stubs", "uv add --dev django-stubs", {
			code = 0,
			stdout = "5.2.0.20250822\n",
			stderr = "",
		})
		helpers.eq("ok", installed.status)
		helpers.eq("django-stubs 5.2.0.20250822", installed.message)

		local missing = health.__stub_probe_item("django_stubs", "django-stubs", "uv add --dev django-stubs", {
			code = 0,
			stdout = "\n",
			stderr = "",
		})
		helpers.eq("info", missing.status)
		helpers.contains(missing.message, "not installed")
		helpers.eq("uv add --dev django-stubs", missing.hint)

		local failed = health.__stub_probe_item("django_stubs", "django-stubs", "uv add --dev django-stubs", {
			code = 1,
			stdout = "",
			stderr = "boom",
		})
		helpers.eq("info", failed.status)
	end)

	helpers.it("checks both LSP stacks in the display order", function()
		helpers.ok(vim.tbl_contains(health.ORDER, "django_types"), "expected django_types")
		helpers.ok(vim.tbl_contains(health.ORDER, "django_stubs"), "expected django_stubs")
		helpers.ok(vim.tbl_contains(health.ORDER, "ty"), "expected ty")
		helpers.ok(vim.tbl_contains(health.ORDER, "pyrefly"), "expected pyrefly")
	end)

	helpers.it("__sort_items follows the display order", function()
		local items = {
			{ name = "completion_ready", status = "ok", message = "" },
			{ name = "project_root", status = "ok", message = "" },
			{ name = "django", status = "ok", message = "" },
		}

		local sorted = health.__sort_items(items)
		helpers.eq("project_root", sorted[1].name)
		helpers.eq("django", sorted[2].name)
		helpers.eq("completion_ready", sorted[3].name)
	end)

	helpers.it("__last_log_error finds the last failure", function()
		local log = table.concat({
			"INFO schema cache generation=1 models=16",
			"ERROR worker crashed",
			"INFO retrying",
			"ERROR worker crashed again",
		}, "\n")

		helpers.eq("ERROR worker crashed again", health.__last_log_error(log))
		helpers.eq(nil, health.__last_log_error("INFO all good"))
	end)

	helpers.it("__pogo_schema_item reports readiness from the log", function()
		local lsp = require("django.lsp")
		local original = lsp.log_path
		local path = vim.fn.tempname() .. ".log"
		vim.fn.writefile({ "INFO schema cache generation=3 models=16" }, path)
		lsp.log_path = function()
			return path
		end

		local item = health.__pogo_schema_item()

		lsp.log_path = original
		vim.fn.delete(path)

		helpers.eq("ok", item.status)
		helpers.contains(item.message, "generation 3")
		helpers.contains(item.message, "16 models")
	end)

	helpers.it("__pogo_schema_item reports a missing log", function()
		local lsp = require("django.lsp")
		local original = lsp.log_path
		lsp.log_path = function()
			return "/nonexistent/pogo.log"
		end

		local item = health.__pogo_schema_item()

		lsp.log_path = original

		helpers.eq("info", item.status)
	end)

	helpers.it("__pogo_diagnostics_item reports an unattached server", function()
		local item = health.__pogo_diagnostics_item()

		helpers.eq("info", item.status)
		helpers.contains(item.message, "not attached")
	end)

	helpers.it("__diagnostics_policy_item echoes the policy", function()
		config.setup({ diagnostics = { pogo = "prefer" } })

		local item = health.__diagnostics_policy_item()

		config.setup({})

		helpers.contains(item.message, "prefer")
	end)
end)
