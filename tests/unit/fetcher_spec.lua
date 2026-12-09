local helpers = require("helpers")
local fetcher = require("django.fetcher")
local state = require("django.fetcher.state")

helpers.describe("fetcher", function()
	helpers.it("queues callbacks while a fetch is in flight", function()
		state.reset()
		state.set_fetching("DjangoViews", true)

		local fired = 0
		local function callback()
			fired = fired + 1
		end

		state.add_pending_callback("DjangoViews", callback)
		state.add_pending_callback("DjangoViews", callback)

		local taken = state.take_pending_callbacks("DjangoViews")
		helpers.eq(2, #taken)
		helpers.eq(0, #state.take_pending_callbacks("DjangoViews"))

		state.reset()
	end)

	helpers.it("reset clears fetching flags and queued callbacks", function()
		state.reset()
		state.set_fetching("DjangoViews", true)
		state.add_pending_callback("DjangoViews", function() end)

		state.reset()

		helpers.eq(false, state.is_fetching("DjangoViews"))
		helpers.eq(0, #state.take_pending_callbacks("DjangoViews"))
	end)

	helpers.it("delivers the fetch result to callbacks queued mid-flight", function()
		local original = fetcher.__fetch_and_store
		fetcher.__fetch_and_store = function()
			return { { pattern = "/blog/" } }
		end

		state.reset()
		state.set_fetching("DjangoViews", true)

		local queued = nil
		fetcher.refresh_with_callback("get_views.py", "DjangoViews", { silent = true }, function(data)
			queued = data
		end)
		helpers.eq(nil, queued)

		state.set_fetching("DjangoViews", false)
		local owned = nil
		fetcher.refresh_with_callback("get_views.py", "DjangoViews", { silent = true }, function(data)
			owned = data
		end)

		fetcher.__fetch_and_store = original
		state.reset()

		helpers.ok(queued ~= nil, "expected the queued callback to fire")
		helpers.eq("/blog/", queued[1].pattern)
		helpers.ok(owned ~= nil, "expected the owning callback to fire")
		helpers.eq("/blog/", owned[1].pattern)
	end)
end)
