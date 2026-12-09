--- Default keymaps for django.nvim.
---
--- Registered from `setup()` so the configured prefix is known at
--- registration time. The `<Plug>` mappings in `plugin/django.lua` are always
--- available for users who prefer their own bindings.
local M = {}

local config = require("django.config")

--- Build the default map entries for a prefix
--- @param prefix string e.g. "<leader>D"
--- @return table[] { key, mode, action, desc, icon }
function M.__maps(prefix)
	local maps = {
		{
			key = prefix .. "v",
			action = function()
				require("django.pickers.views").show()
			end,
			desc = "Django Views",
			icon = "󰖟",
		},
		{
			key = prefix .. "m",
			action = function()
				require("django.pickers.models").show()
			end,
			desc = "Django Models",
			icon = "󰆼",
		},
		{
			key = prefix .. "r",
			action = function()
				require("django").refresh_all()
			end,
			desc = "Django Refresh All",
			icon = "󰑓",
		},
		{
			key = prefix .. "c",
			action = function()
				require("django").clear_all_cache()
			end,
			desc = "Django Clear All Cache",
			icon = "󰃨",
		},
		{
			key = prefix .. "s",
			action = function()
				require("django.shell").toggle()
			end,
			desc = "Django Shell",
			icon = "",
		},
		{
			key = prefix .. "s",
			mode = "v",
			action = function()
				require("django.shell").send_selection()
			end,
			desc = "Django Shell: Send Selection",
			icon = "",
		},
		{
			key = prefix .. "t",
			action = function()
				require("django.templates.navigate").goto_template()
			end,
			desc = "Django Template",
			icon = "󰈙",
		},
		{
			key = prefix .. "u",
			action = function()
				local result = require("django.urls.navigate").goto_url()
				if result == false then
					vim.notify(
						"No URL name at the cursor (try a reverse()/redirect() string, a {% url %} tag, a path() in urls.py, or a view definition)",
						vim.log.levels.WARN
					)
				end
			end,
			desc = "Django: go to URL view",
			icon = "󰌷",
		},
		{
			key = prefix .. "w",
			action = function()
				require("django.why").open()
			end,
			desc = "Django Why",
			icon = "?",
		},
		{
			key = prefix .. "h",
			action = function()
				require("django.health").open_report()
			end,
			desc = "Django Doctor",
			icon = "✚",
		},
		{
			key = prefix .. "a",
			action = function()
				require("django.status").open()
			end,
			desc = "Django Status",
			icon = "◉",
		},
		{
			key = prefix .. "x",
			action = function()
				require("django.diagnostics.orm").publish(0)
			end,
			desc = "Django Diagnostics",
			icon = "⚠",
		},
		{
			key = prefix .. "i",
			action = function()
				local enabled = require("django.annotations.views").toggle()
				vim.notify("Django view hints " .. (enabled and "enabled" or "disabled"))
			end,
			desc = "Django View Hints",
			icon = "»",
		},
	}

	local manage_suffixes = {
		DjangoMigrate = "mi",
		DjangoMakeMigrations = "ma",
		DjangoCheck = "c",
		DjangoTest = "t",
		DjangoRunserver = "r",
		DjangoShowmigrations = "s",
	}

	for _, command in ipairs(require("django.manage").commands) do
		local suffix = manage_suffixes[command.name]
		if suffix then
			local args = vim.deepcopy(command.args)
			maps[#maps + 1] = {
				key = prefix .. "g" .. suffix,
				action = function()
					require("django.manage").run(vim.deepcopy(args))
				end,
				desc = command.desc,
			}
		end
	end

	return maps
end

--- Register the default keymaps unless disabled in config
function M.setup()
	local keymaps = config.current.keymaps or {}
	if keymaps.enabled == false then
		return
	end

	local prefix = keymaps.prefix or "<leader>D"
	local maps = M.__maps(prefix)

	for _, map in ipairs(maps) do
		vim.keymap.set(map.mode or "n", map.key, map.action, { desc = map.desc })
	end

	local ok, which_key = pcall(require, "which-key")
	if ok then
		local wk_mappings = {
			{ prefix, group = "django.nvim", icon = "" },
			{ prefix .. "g", group = "django.nvim manage" },
		}
		for _, map in ipairs(maps) do
			table.insert(wk_mappings, { map.key, desc = map.desc, icon = map.icon, mode = map.mode or "n" })
		end
		which_key.add(wk_mappings)
	end
end

return M
