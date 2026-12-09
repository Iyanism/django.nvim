local M = {}

local config = require("django.config")

function M.setup(opts)
	config.setup(opts)

	require("django.pickers.views").setup()
	require("django.pickers.models").setup()
	require("django.completions").setup()
	require("django.templates").setup()
	require("django.urls").setup()
	require("django.annotations.views").setup()

	require("django.watcher").setup()
	require("django.diagnostics.orm").setup()
	require("django.lsp").setup()
	require("django.status").setup()
	require("django.notify").setup()
	require("django.keymaps").setup()
end

function M.refresh_all()
	require("django.pickers.views").refresh()
	require("django.pickers.models").refresh()
	require("django.completions").refresh()
	require("django.templates").refresh()
	require("django.urls").refresh()
end

function M.clear_all_cache()
	local cache_dir = vim.fn.stdpath("cache") .. "/django.nvim"
	if vim.fn.isdirectory(cache_dir) == 1 then
		vim.fn.delete(cache_dir, "rf")
		vim.fn.mkdir(cache_dir, "p")
		require("django.fetcher.state").reset()
		require("django.completions.core.model_data").clear()
		require("django.templates.data").clear()
		require("django.urls.data").clear()
		require("django.status").reset()
		require("django.notify").reset()
		vim.notify("Django cache cleared successfully", vim.log.levels.INFO)
	end
end

return M
