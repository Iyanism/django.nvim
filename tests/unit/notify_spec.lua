local helpers = require("helpers")
local config = require("django.config")
local notify = require("django.notify")
local cache = require("django.fetcher.cache")

--- Create a temporary project root with manage.py
--- @return string
local function make_root()
	local root = vim.fn.tempname()
	vim.fn.mkdir(root, "p")
	vim.fn.writefile({ "# manage" }, root .. "/manage.py")
	return root
end

--- Remove cache files created for a temporary root
--- @param root string
local function cleanup(root)
	for _, name in ipairs(require("django.status").INDEX_NAMES) do
		vim.fn.delete(cache.path(name, root))
	end
	vim.fn.delete(root, "rf")
end

--- Run a function with a fake attached UI
--- @param fn function
local function with_ui(fn)
	local original = vim.api.nvim_list_uis
	vim.api.nvim_list_uis = function()
		return { {} }
	end

	local ok, err = pcall(fn)

	vim.api.nvim_list_uis = original
	if not ok then
		error(err, 0)
	end
end

--- Run a function with captured notifications
--- @param fn function
--- @return table[]
local function capture(fn)
	local messages = {}
	local original = vim.notify
	vim.notify = function(message, level)
		messages[#messages + 1] = { message = message, level = level }
	end

	local ok, err = pcall(fn)

	vim.notify = original
	if not ok then
		error(err, 0)
	end

	return messages
end

helpers.describe("notify", function()
	helpers.it("announces the first index once, with the default level", function()
		config.setup({})
		notify.reset()
		local root = make_root()
		vim.fn.writefile(
			{ '{"models":{"Post":{},"User":{}}}' },
			cache.path("completions_v2", root)
		)
		vim.fn.writefile({ '{"names":["a","b"]}' }, cache.path("DjangoUrls", root))

		local messages = capture(function()
			with_ui(function()
				notify.__maybe_notify("completions_v2", root)
				notify.__maybe_notify("completions_v2", root)
			end)
		end)

		cleanup(root)

		helpers.eq(1, #messages)
		helpers.eq("Django indexes ready: 2 models, 2 URLs", messages[1].message)
		helpers.eq(vim.log.levels.INFO, messages[1].level)
	end)

	helpers.it("omits indexes that do not exist", function()
		config.setup({})
		local root = make_root()
		vim.fn.writefile({ '{"models":{"Post":{}}}' }, cache.path("completions_v2", root))

		local summary = notify.__summary(root)

		cleanup(root)

		helpers.eq("Django indexes ready: 1 models", summary)
	end)

	helpers.it("stays quiet when nothing is cached", function()
		config.setup({})
		local root = make_root()

		local summary = notify.__summary(root)
		local messages = capture(function()
			with_ui(function()
				notify.__maybe_notify("completions_v2", root)
			end)
		end)

		cleanup(root)

		helpers.eq(nil, summary)
		helpers.eq(0, #messages)
	end)

	helpers.it("only reacts to the completion index", function()
		config.setup({})
		notify.reset()
		local root = make_root()
		vim.fn.writefile({ '{"models":{"Post":{}}}' }, cache.path("completions_v2", root))

		local messages = capture(function()
			with_ui(function()
				notify.__maybe_notify("DjangoUrls", root)
			end)
		end)

		cleanup(root)

		helpers.eq(0, #messages)
	end)

	helpers.it("stays quiet without an attached UI", function()
		config.setup({})
		notify.reset()
		local root = make_root()
		vim.fn.writefile({ '{"models":{"Post":{}}}' }, cache.path("completions_v2", root))

		local messages = capture(function()
			notify.__maybe_notify("completions_v2", root)
		end)

		cleanup(root)

		helpers.eq(0, #messages)
	end)

	helpers.it("can be disabled", function()
		config.setup({ notify = { on_first_index = false } })
		notify.reset()
		local root = make_root()
		vim.fn.writefile({ '{"models":{"Post":{}}}' }, cache.path("completions_v2", root))

		local messages = capture(function()
			with_ui(function()
				notify.__maybe_notify("completions_v2", root)
			end)
		end)

		cleanup(root)

		helpers.eq(0, #messages)
		config.setup({})
	end)

	helpers.it("honours a custom level", function()
		config.setup({ notify = { level = vim.log.levels.WARN } })
		notify.reset()
		local root = make_root()
		vim.fn.writefile({ '{"models":{"Post":{}}}' }, cache.path("completions_v2", root))

		local messages = capture(function()
			with_ui(function()
				notify.__maybe_notify("completions_v2", root)
			end)
		end)

		cleanup(root)

		helpers.eq(1, #messages)
		helpers.eq(vim.log.levels.WARN, messages[1].level)
		config.setup({})
	end)

	config.setup({})
	notify.reset()
end)
