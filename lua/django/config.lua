local M = {}

M.default = {
	python = nil, -- string|string[]: explicit interpreter, e.g. "/path/.venv/bin/python" or { "uv", "run", "python" }
	views = {
		include_third_party = false, -- also list installed-app routes (admin, debug toolbar, …)
		auto_refresh = {
			on_picker_open = true,
			file_watch_patterns = {
				"**/urls.py",
				"**/views.py",
				"**/view.py",
				"**/*views.py",
				"**/*view.py",
				"**/*viewset.py",
				"**/*view_set.py",
				"**/*api.py",
			},
		},
	},
	models = {
		auto_refresh = {
			on_picker_open = true,
			file_watch_patterns = { "**/models.py", "**/models/*.py" },
		},
	},
	completions = {
		auto_refresh = {
			file_watch_patterns = { "**/models.py", "**/models/*.py" },
		},
		provenance = {
			enabled = true, -- prefix completion details with their source
			label = "django", -- provenance label preceding the category
			icons = {
				field = "ƒ",
				relation = "→",
				lookup = "≈",
				manager = "⚙",
				meta = "◇",
				template = "󰈙",
				url = "󰌷",
			},
		},
	},
	templates = {
		enabled = true, -- complete template paths in Python and Django templates
		include_third_party = false, -- also offer templates from installed apps (site-packages)
		goto_definition = true, -- map gd in template buffers when gd is free
		auto_refresh = {
			file_watch_patterns = { "**/templates/**", "**/settings.py" },
		},
	},
	urls = {
		enabled = true, -- complete URL names in Python and Django templates
		include_third_party = false, -- also offer admin/auth/DRF URL names
		goto_definition = true, -- map gd in template buffers when gd is free
		goto_target = "view", -- "view" jumps to the view, "pattern" to the path() line
		auto_refresh = {
			file_watch_patterns = { "**/urls.py" },
		},
	},
	annotations = {
		views = {
			enabled = true, -- show route hints below view definitions
			show_names = false, -- append reverse URL names to the hints
		},
	},
	shell = {
		command = "shell", -- "shell", "shell_plus", "shell_plus --ipython", etc.
		position = "right", -- "bottom", "top", "left", "right", "float"
		env = {}, -- explicit environment variables (e.g. { DJANGO_SETTINGS_MODULE = "myproject.settings" })
	},
	manage = {
		position = "right", -- terminal position for manage.py commands
		auto_close = false, -- keep output visible after the command finishes
	},
	diagnostics = {
		enabled = true, -- static ORM path diagnostics on write
		debounce_ms = 300, -- delay before a buffer is checked
		-- How ORM diagnostics are shared with an attached pogo server:
		--   "auto"   our checks always run, Pogo duplicates are suppressed
		--   "prefer" Pogo owns ORM diagnostics whenever it is attached
		--   "ignore" always publish our own diagnostics
		pogo = "auto",
	},
	lsp = {
		ty = { enabled = false }, -- start ty (https://github.com/astral-sh/ty) for Python buffers
		pyrefly = { enabled = false }, -- start pyrefly (https://pyrefly.org) for Python buffers
		pogo = { enabled = false }, -- start pogo (Django ORM aware server) for Python buffers
	},
	status = {
		enabled = true, -- expose require("django.status").statusline()
		stale_after = 300, -- seconds before an index is considered stale
		detail = false, -- append the cache age to the statusline segment
	},
	notify = {
		on_first_index = true, -- announce index sizes after the first build
		level = vim.log.levels.INFO, -- notification level
	},
	keymaps = {
		enabled = true, -- install the default <leader>D… maps
		prefix = "<leader>D", -- map prefix (e.g. "<leader>Dj" for the old layout)
	},
}

M.current = vim.deepcopy(M.default)

function M.setup(opts)
	M.current = vim.tbl_deep_extend("force", M.default, opts or {})
end

return M
