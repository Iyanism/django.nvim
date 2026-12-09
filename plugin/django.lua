if vim.g.loaded_django_nvim then
	return
end
vim.g.loaded_django_nvim = true

vim.api.nvim_create_user_command("DjangoViews", function()
	require("django.pickers.views").show()
end, {})

vim.api.nvim_create_user_command("DjangoViewsRefresh", function()
	require("django.pickers.views").refresh()
end, {})

vim.api.nvim_create_user_command("DjangoModels", function()
	require("django.pickers.models").show()
end, {})

vim.api.nvim_create_user_command("DjangoModelsRefresh", function()
	require("django.pickers.models").refresh()
end, {})

vim.api.nvim_create_user_command("DjangoCompletionsRefresh", function()
	require("django.completions").refresh()
end, {})

vim.api.nvim_create_user_command("DjangoTemplatesRefresh", function()
	require("django.templates").refresh()
end, {})

vim.api.nvim_create_user_command("DjangoUrlsRefresh", function()
	require("django.urls").refresh()
end, {})

vim.api.nvim_create_user_command("DjangoViewHints", function(opts)
	local state = opts.args ~= "" and opts.args or nil
	local enabled = require("django.annotations.views").toggle(state)
	vim.notify("Django view hints " .. (enabled and "enabled" or "disabled"))
end, {
	nargs = "?",
	complete = function()
		return { "enable", "disable" }
	end,
	desc = "Toggle the Django view route hints",
})

vim.api.nvim_create_user_command("DjangoTemplate", function(opts)
	local result = require("django.templates.navigate").goto_template({ name = opts.args })
	if result == false then
		vim.notify("No template literal under the cursor", vim.log.levels.WARN)
	end
end, { nargs = "?", desc = "Open the Django template under the cursor or by name" })

vim.api.nvim_create_user_command("DjangoUrl", function(opts)
	local result = require("django.urls.navigate").goto_url({ name = opts.args })
	if result == false then
		vim.notify(
			"No URL name at the cursor (try a reverse()/redirect() string, a {% url %} tag, a path() in urls.py, or a view definition)",
			vim.log.levels.WARN
		)
	end
end, { nargs = "?", desc = "Open the view for the Django URL under the cursor or by name" })

vim.api.nvim_create_user_command("DjangoRefreshAll", function()
	require("django").refresh_all()
end, {})

vim.api.nvim_create_user_command("DjangoClearAllCache", function()
	require("django").clear_all_cache()
end, {})

vim.api.nvim_create_user_command("DjangoShell", function()
	require("django.shell").toggle()
end, {})

vim.api.nvim_create_user_command("DjangoShellClose", function()
	require("django.shell").close()
end, {})

vim.api.nvim_create_user_command("DjangoDiagnostics", function()
	require("django.diagnostics.orm").publish(0)
end, { desc = "Check the ORM paths of the current buffer" })

vim.api.nvim_create_user_command("DjangoDoctor", function()
	require("django.health").open_report()
end, { desc = "Diagnose the django.nvim environment" })

vim.api.nvim_create_user_command("DjangoStatus", function()
	require("django.status").open()
end, { desc = "Show the current Django cache status" })

vim.api.nvim_create_user_command("DjangoWhy", function(opts)
	local method = opts.args ~= "" and opts.args or nil
	require("django.why").open(method)
end, { nargs = "?", desc = "Explain the Django completion context at the cursor" })

for _, command in ipairs(require("django.manage").commands) do
	vim.api.nvim_create_user_command(command.name, function(opts)
		local args = vim.deepcopy(command.args)
		vim.list_extend(args, opts.fargs or {})
		require("django.manage").run(args)
	end, { nargs = command.nargs or 0, desc = command.desc })
end

vim.api.nvim_create_user_command("DjangoManage", function(opts)
	local args = opts.fargs or {}
	if #args == 0 then
		vim.notify("Usage: :DjangoManage <manage.py args>", vim.log.levels.WARN)
		return
	end
	require("django.manage").run(args)
end, { nargs = "*", desc = "Run a manage.py command" })

-- <Plug> mappings for users who prefer their own bindings; the default
-- <leader>D maps are registered by django.keymaps.setup() from setup().
local plugs = {
	{ "django-views", function()
		require("django.pickers.views").show()
	end, "Django Views" },
	{ "django-models", function()
		require("django.pickers.models").show()
	end, "Django Models" },
	{ "django-refresh-all", function()
		require("django").refresh_all()
	end, "Django Refresh All" },
	{ "django-clear-cache", function()
		require("django").clear_all_cache()
	end, "Django Clear All Cache" },
	{ "django-shell", function()
		require("django.shell").toggle()
	end, "Django Shell" },
	{ "django-goto-template", function()
		require("django.templates.navigate").goto_template()
	end, "Django: go to template" },
	{ "django-goto-url", function()
		local result = require("django.urls.navigate").goto_url()
		if result == false then
			vim.notify(
				"No URL name at the cursor (try a reverse()/redirect() string, a {% url %} tag, a path() in urls.py, or a view definition)",
				vim.log.levels.WARN
			)
		end
	end, "Django: go to URL view" },
	{ "django-why", function()
		require("django.why").open()
	end, "Django Why" },
	{ "django-doctor", function()
		require("django.health").open_report()
	end, "Django Doctor" },
	{ "django-status", function()
		require("django.status").open()
	end, "Django Status" },
	{ "django-diagnostics", function()
		require("django.diagnostics.orm").publish(0)
	end, "Django Diagnostics" },
	{ "django-view-hints", function()
		local enabled = require("django.annotations.views").toggle()
		vim.notify("Django view hints " .. (enabled and "enabled" or "disabled"))
	end, "Django View Hints" },
}

for _, plug in ipairs(plugs) do
	vim.keymap.set("n", "<Plug>(" .. plug[1] .. ")", plug[2], { desc = plug[3] })
end

for _, command in ipairs(require("django.manage").commands) do
	local slug = command.name:gsub("^Django", ""):lower()
	local args = vim.deepcopy(command.args)
	vim.keymap.set("n", "<Plug>(django-" .. slug .. ")", function()
		require("django.manage").run(vim.deepcopy(args))
	end, { desc = command.desc })
end

