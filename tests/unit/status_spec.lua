local helpers = require("helpers")
local config = require("django.config")
local status = require("django.status")
local cache = require("django.fetcher.cache")

--- Create a temporary project root with manage.py
--- @return string
local function make_root()
	local root = vim.fn.tempname()
	vim.fn.mkdir(root, "p")
	vim.fn.writefile({ "# manage" }, root .. "/manage.py")
	return root
end

--- Write a minimal cache payload for every tracked index
--- @param root string
local function write_caches(root)
	local payloads = {
		DjangoViews = "[]",
		DjangoModels = "[]",
		completions_v2 = '{"models":{}}',
		DjangoTemplates = '{"names":[]}',
		DjangoUrls = '{"names":[]}',
	}

	for name, payload in pairs(payloads) do
		vim.fn.writefile({ payload }, cache.path(name, root))
	end
end

--- Remove cache files created for a temporary root
--- @param root string
local function cleanup(root)
	for _, name in ipairs(status.INDEX_NAMES) do
		vim.fn.delete(cache.path(name, root))
	end
	vim.fn.delete(root, "rf")
end

helpers.describe("status", function()
	helpers.it("ships with the statusline enabled", function()
		config.setup({})

		helpers.eq(true, config.current.status.enabled)
		helpers.eq(300, config.current.status.stale_after)
		helpers.eq(false, config.current.status.detail)
	end)

	helpers.it("reports idle without a project root", function()
		config.setup({})
		local original = require("django.utils").get_project_root
		require("django.utils").get_project_root = function()
			return nil
		end

		local snapshot = status.state()
		local line = status.statusline()

		require("django.utils").get_project_root = original

		helpers.eq("idle", snapshot.state)
		helpers.eq(nil, snapshot.root)
		helpers.eq("dj: —", line)
	end)

	helpers.it("reports empty before any index is built", function()
		config.setup({})
		status.reset()
		local root = make_root()

		local snapshot = status.state(root)

		cleanup(root)

		helpers.eq("empty", snapshot.state)
		helpers.eq(nil, snapshot.age)
		helpers.eq(5, vim.tbl_count(snapshot.indexes))
	end)

	helpers.it("reports ready when every index exists", function()
		config.setup({})
		status.reset()
		local root = make_root()
		write_caches(root)

		local snapshot = status.state(root)

		cleanup(root)

		helpers.eq("ready", snapshot.state)
		helpers.ok(snapshot.age ~= nil, "expected an age")
		for _, name in ipairs(status.INDEX_NAMES) do
			helpers.eq(true, snapshot.indexes[name].exists, name .. " should exist")
			helpers.eq(false, snapshot.indexes[name].stale, name .. " should be fresh")
		end
	end)

	helpers.it("reports stale after the threshold", function()
		config.setup({ status = { stale_after = 300 } })
		status.reset()
		local root = make_root()
		write_caches(root)

		local project = status.__project(root)
		project.indexes.completions_v2.last_ok = os.time() - 400

		local snapshot = status.state(root)

		cleanup(root)

		helpers.eq("stale", snapshot.state)
		helpers.eq(true, snapshot.indexes.completions_v2.stale)
	end)

	helpers.it("reports stale when a source file is newer than the cache", function()
		config.setup({})
		status.reset()
		local root = make_root()
		write_caches(root)

		local project = status.__project(root)
		project.indexes.DjangoModels.last_ok = 10
		project.watermarks = { DjangoModels = 20 }

		local snapshot = status.state(root)

		cleanup(root)

		helpers.eq("stale", snapshot.state)
		helpers.eq(true, snapshot.indexes.DjangoModels.stale)
	end)

	helpers.it("reports refreshing while a fetch is in flight", function()
		config.setup({})
		status.reset()
		local root = make_root()
		write_caches(root)

		status.note_start("DjangoViews", root)
		local snapshot = status.state(root)

		cleanup(root)

		helpers.eq("refreshing", snapshot.state)
		helpers.eq(true, snapshot.indexes.DjangoViews.fetching)
	end)

	helpers.it("reports the last refresh error and clears it on success", function()
		config.setup({})
		status.reset()
		local root = make_root()
		write_caches(root)

		status.note_result("completions_v2", root, false, "settings exploded")
		local failed = status.state(root)
		helpers.eq("error", failed.state)
		helpers.eq("completions_v2", failed.last_error.cache)
		helpers.contains(failed.last_error.message, "settings exploded")

		status.note_result("completions_v2", root, true, "ok")
		local recovered = status.state(root)

		cleanup(root)

		helpers.eq("ready", recovered.state)
		helpers.eq(nil, recovered.last_error)
	end)

	helpers.it("formats the statusline segment", function()
		config.setup({ status = { enabled = true, detail = false } })

		helpers.eq("dj: ready", status.__line({ state = "ready", age = 0 }, false))
		helpers.eq("dj: ready (5m)", status.__line({ state = "ready", age = 300 }, true))
		helpers.eq("dj: refreshing…", status.__line({ state = "refreshing" }, false))
		helpers.eq("dj: —", status.__line({ state = "idle" }, false))
	end)

	helpers.it("can be disabled", function()
		config.setup({ status = { enabled = false } })

		helpers.eq("", status.statusline())

		config.setup({})
	end)

	helpers.it("counts cached entries", function()
		config.setup({})
		status.reset()
		local root = make_root()
		vim.fn.writefile({ '{"models":{"Post":{},"User":{}}}' }, cache.path("completions_v2", root))
		vim.fn.writefile({ '{"names":["a","b","c"]}' }, cache.path("DjangoUrls", root))

		local models = status.count("completions_v2", root)
		local urls = status.count("DjangoUrls", root)
		local missing = status.count("DjangoViews", root)

		cleanup(root)

		helpers.eq(2, models)
		helpers.eq(3, urls)
		helpers.eq(nil, missing)
	end)

	helpers.it("counts only project views unless third-party views are included", function()
		config.setup({})
		status.reset()
		local root = make_root()
		vim.fn.writefile(
			{ '[{"pattern":"/blog/"},{"pattern":"/admin/","in_project":false},{"pattern":"/shop/","in_project":true}]' },
			cache.path("DjangoViews", root)
		)

		local project_only = status.count("DjangoViews", root)

		config.setup({ views = { include_third_party = true } })
		local all = status.count("DjangoViews", root)

		config.setup({})

		cleanup(root)

		helpers.eq(2, project_only)
		helpers.eq(3, all)
	end)

	helpers.it("builds the :DjangoStatus report from health items and tracker rows", function()
		config.setup({})
		status.reset()
		local root = make_root()
		vim.fn.writefile({ '{"models":{"Post":{},"User":{}}}' }, cache.path("completions_v2", root))

		status.note_django_version("5.2.8", root)
		status.note_result("completions_v2", root, false, "settings exploded")
		local snapshot = status.state(root)
		local items = {
			{ name = "project_root", status = "ok", message = "/tmp/project", hint = "should be hidden" },
			{ name = "interpreter", status = "ok", message = "uv run python (uv)" },
			{ name = "python_executable", status = "ok", message = "/tmp/python" },
			{ name = "settings_module", status = "ok", message = "project.settings" },
			{ name = "diagnostics_policy", status = "ok", message = "static checks enabled" },
			{ name = "python_lsp", status = "warn", message = "no LSP client attached", hint = "install pyright" },
			{ name = "treesitter_python", status = "ok", message = "python parser available" },
			{ name = "cache:completions_v2", status = "ok", message = "/cache/completions.json" },
			{ name = "cache:DjangoViews", status = "warn", message = "not cached", hint = "run :DjangoRefreshAll" },
			{ name = "templates", status = "ok", message = "2 template(s)" },
			{ name = "urls", status = "ok", message = "3 URL name(s)" },
			{ name = "annotations_views", status = "ok", message = "view hints enabled" },
			{ name = "completion_ready", status = "ok", message = "ready" },
		}

		local lines = status.report_lines(items, snapshot)
		local text = table.concat(lines, "\n")

		cleanup(root)

		helpers.eq("# django.nvim status", lines[1])
		helpers.contains(text, "`dj: error`")
		helpers.contains(text, "**django**: Django 5.2.8 (last probe)")
		helpers.contains(text, "**cache:completions_v2**: 2 models")
		helpers.contains(text, "last refresh failed: settings exploded")
		helpers.contains(text, "**cache:DjangoViews**: not cached")
		helpers.contains(text, "hint: install pyright")
		helpers.ok(not text:find("should be hidden", 1, true), "ok items must not render hints")
	end)

	helpers.it("falls back to a dash before the first doctor probe", function()
		local item = status.__django_item({})

		helpers.eq("info", item.status)
		helpers.contains(item.message, "— (run :DjangoDoctor)")
		helpers.eq("function", type(status.open))
	end)

	config.setup({})
	status.reset()
end)
