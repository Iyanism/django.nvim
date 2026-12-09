local helpers = require("helpers")
local config = require("django.config")
local fetcher = require("django.fetcher")
local views_module = require("django.pickers.views")
local views_picker = views_module.show

--- Install a fake snacks picker and capture its options
--- @return table captured
local function install_snacks()
	local captured = { picks = 0 }
	local original = package.loaded["snacks"]
	package.loaded["snacks"] = {
		picker = {
			pick = function(opts)
				captured.picks = captured.picks + 1
				captured.opts = opts
				captured.win = 424200 + captured.picks
				return { win = captured.win }
			end,
		},
	}

	return captured, original
end

--- Run a function with stubbed fetcher accessors
--- @param opts table { cached = function, refresh = function }
--- @param fn function
local function with_fetcher(opts, fn)
	local original_cached = fetcher.get_cached_data
	local original_refresh = fetcher.refresh_with_callback
	fetcher.get_cached_data = opts.cached
	fetcher.refresh_with_callback = opts.refresh

	local ok, err = pcall(fn)

	fetcher.get_cached_data = original_cached
	fetcher.refresh_with_callback = original_refresh
	if not ok then
		error(err, 0)
	end
end

helpers.describe("views picker", function()
	helpers.it("opens after a cold fetch without fetching twice", function()
		config.setup({})
		local captured, original_snacks = install_snacks()
		local item = { pattern = "/blog/", view = "blog.views.post_list", file = "/tmp/views.py" }
		local fetched = false
		local refreshes = 0

		local finder_items = nil
		with_fetcher({
			cached = function()
				return fetched and { item } or {}
			end,
			refresh = function(_script, _cache, _opts, callback)
				refreshes = refreshes + 1
				fetched = true
				if callback then
					callback({ item })
				end
			end,
		}, function()
			views_picker()
			finder_items = captured.opts.finder()
		end)

		package.loaded["snacks"] = original_snacks

		helpers.eq(1, captured.picks)
		helpers.eq(1, refreshes)
		helpers.eq(1, #finder_items)
		helpers.ok(finder_items[1].text ~= nil, "expected prepared search text")
	end)

	helpers.it("opens immediately on a warm cache and refreshes on open", function()
		config.setup({})
		local captured, original_snacks = install_snacks()
		local item = { pattern = "/blog/", view = "blog.views.post_list", file = "/tmp/views.py" }
		local refreshes = 0

		with_fetcher({
			cached = function()
				return { item }
			end,
			refresh = function()
				refreshes = refreshes + 1
			end,
		}, function()
			views_picker()
		end)

		package.loaded["snacks"] = original_snacks

		helpers.eq(1, captured.picks)
		helpers.eq(1, refreshes)
	end)

	helpers.it("still opens and warns when a cold fetch finds nothing", function()
		config.setup({})
		local captured, original_snacks = install_snacks()
		local messages = {}
		local original_notify = vim.notify
		vim.notify = function(message, level)
			messages[#messages + 1] = { message = message, level = level }
		end

		with_fetcher({
			cached = function()
				return {}
			end,
			refresh = function(_script, _cache, _opts, callback)
				if callback then
					callback({})
				end
			end,
		}, function()
			views_picker()
		end)

		vim.notify = original_notify
		package.loaded["snacks"] = original_snacks

		helpers.eq(1, captured.picks)
		helpers.eq(1, #messages)
		helpers.contains(messages[1].message, "No Django DjangoViews data found")
		helpers.eq(vim.log.levels.WARN, messages[1].level)
	end)

	helpers.it("hides third-party endpoints unless opted in", function()
		local items = {
			{ pattern = "/blog/", in_project = true },
			{ pattern = "/admin/", in_project = false },
			{ pattern = "/legacy/", in_project = false },
			{ pattern = "/unflagged/" },
		}

		local hidden = views_module.__filter_items(items, false)
		helpers.eq(2, #hidden)
		helpers.eq("/blog/", hidden[1].pattern)
		helpers.eq("/unflagged/", hidden[2].pattern)

		local shown = views_module.__filter_items(items, true)
		helpers.eq(4, #shown)
	end)

	helpers.it("passes finder items through the third-party filter", function()
		config.setup({})
		local captured, original_snacks = install_snacks()
		local project_item = { pattern = "/blog/", view = "blog.views.post_list", file = "/tmp/views.py", in_project = true }
		local admin_item = { pattern = "/admin/", view = "admin.index", file = "/site-packages/admin.py", in_project = false }
		local finder_items = nil

		with_fetcher({
			cached = function()
				return { project_item, admin_item }
			end,
			refresh = function() end,
		}, function()
			views_picker()
			finder_items = captured.opts.finder()
		end)

		package.loaded["snacks"] = original_snacks

		helpers.eq(1, #finder_items)
		helpers.eq("/blog/", finder_items[1].pattern)
	end)

	config.setup({})
end)
