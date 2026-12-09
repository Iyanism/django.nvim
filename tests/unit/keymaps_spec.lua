local helpers = require("helpers")
local config = require("django.config")
local keymaps = require("django.keymaps")

--- Collect map keys for a prefix
--- @param prefix string
--- @return table<string, boolean>
local function keys_for(prefix)
	local keys = {}
	for _, map in ipairs(keymaps.__maps(prefix)) do
		keys[map.key] = true
	end
	return keys
end

helpers.describe("keymaps", function()
	helpers.it("defaults to the <leader>D prefix", function()
		config.setup({})

		helpers.eq(true, config.current.keymaps.enabled)
		helpers.eq("<leader>D", config.current.keymaps.prefix)

		local keys = keys_for("<leader>D")
		for _, key in ipairs({
			"<leader>Dv",
			"<leader>Dm",
			"<leader>Dr",
			"<leader>Dc",
			"<leader>Ds",
			"<leader>Dt",
			"<leader>Du",
			"<leader>Dw",
			"<leader>Dh",
			"<leader>Da",
			"<leader>Dx",
			"<leader>Di",
			"<leader>Dgmi",
			"<leader>Dgma",
			"<leader>Dgc",
			"<leader>Dgt",
			"<leader>Dgr",
			"<leader>Dgs",
		}) do
			helpers.ok(keys[key], "missing map " .. key)
		end
		helpers.eq(nil, keys["<leader>Djv"])
	end)

	helpers.it("honours a custom prefix", function()
		local keys = keys_for("<leader>Dj")

		helpers.ok(keys["<leader>Djv"], "missing <leader>Djv")
		helpers.ok(keys["<leader>Djgmi"], "missing <leader>Djgmi")
		helpers.eq(nil, keys["<leader>Dv"])
	end)

	helpers.it("registers nothing when disabled", function()
		config.setup({ keymaps = { enabled = false, prefix = "<leader>Qq" } })

		keymaps.setup()

		helpers.eq("", vim.fn.maparg("<leader>Qqv", "n"))
	end)

	helpers.it("registers the configured prefix from setup", function()
		config.setup({ keymaps = { prefix = "<leader>Qq" } })

		keymaps.setup()

		helpers.ok(vim.fn.maparg("<leader>Qqv", "n") ~= "", "expected <leader>Qqv to be mapped")
		helpers.ok(vim.fn.maparg("<leader>Qqgmi", "n") ~= "", "expected <leader>Qqgmi to be mapped")

		for _, map in ipairs(keymaps.__maps("<leader>Qq")) do
			pcall(vim.keymap.del, map.mode or "n", map.key)
		end

		config.setup({})
	end)
end)
