return function(t)
	local Repeats = require("../src/Integrations/Detection/Repeats")

	t.describe("Repeats", function()
		t.test("stops a repeated key until the window passes", function()
			local Tracker = Repeats.new(2, 60)

			t.expect(Repeats.Allow(Tracker, "a", 0)).is(true)
			t.expect(Repeats.Allow(Tracker, "a", 1)).is(true)
			t.expect(Repeats.Allow(Tracker, "a", 2)).is(false)
			t.expect(Repeats.Allow(Tracker, "b", 2)).is(true)
			t.expect(Repeats.Allow(Tracker, "a", 60)).is(true)
		end)

		t.test("groups by traceback, then by message without its numbers", function()
			t.expect(Repeats.Key("one", "A, line 1")).is(Repeats.Key("two", "A, line 1"))
			t.expect(Repeats.Key("player 12 left")).is(Repeats.Key("player 345 left"))
			t.expect(Repeats.Key("one", " ")).is("one")
		end)

		t.test("does not grow without bound", function()
			local Tracker = Repeats.new()

			for Index = 1, Repeats.MaximumKeys * 3 do
				Repeats.Allow(Tracker, `key {Index}`, 0)
			end

			local Count = 0

			for _ in Tracker.Entries do
				Count += 1
			end

			t.expect(Count <= Repeats.MaximumKeys).is(true)
		end)
	end)
end
