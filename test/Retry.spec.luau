return function(t)
	local Retry = require("../src/Transport/Retry")

	local function Setup(): any
		local State = { Now = 0, Online = false, Sent = {}, Delays = {}, Next = nil :: any }

		State.Queue = Retry.new({
			Send = function(Item)
				if State.Online and Item.Body ~= "poison" then
					table.insert(State.Sent, Item.Body)

					return true
				end

				return false
			end,
			Schedule = function(Delay, Callback)
				table.insert(State.Delays, Delay)
				State.Next = function()
					State.Next = nil
					State.Now += Delay
					Callback()
				end
			end,
			Clock = function()
				return State.Now
			end,
		})

		return State
	end

	t.describe("Retry", function()
		t.test("only retries failures that can pass", function()
			t.expect(Retry.IsTransient(503)).is(true)
			t.expect(Retry.IsTransient(408)).is(true)
			t.expect(Retry.IsTransient(400)).is(false)
			t.expect(Retry.IsTransient(429)).is(false)
			t.expect(Retry.IsTransient(200)).is(false)
		end)

		t.test("waits longer each time, then sends everything once", function()
			local State = Setup()

			Retry.Push(State.Queue, "a")
			Retry.Push(State.Queue, "b")
			State.Next()
			State.Next()
			State.Online = true
			State.Next()

			t.expect(State.Delays[1]).is(5)
			t.expect(State.Delays[2]).is(10)
			t.expect(State.Delays[3]).is(20)
			t.expect(#State.Sent).is(2)
			t.expect(State.Next).is(nil)
			t.expect(State.Queue.Delay).is(Retry.FirstDelay)
		end)

		t.test("does not let one bad event hold up the rest", function()
			local State = Setup()
			State.Online = true

			Retry.Push(State.Queue, "poison")
			Retry.Push(State.Queue, "a")
			State.Next()
			State.Next()

			t.expect(State.Sent[1]).is("a")
		end)

		t.test("gives up on old events and stops", function()
			local State = Setup()
			local Steps = 0

			Retry.Push(State.Queue, "a")

			while State.Next ~= nil and Steps < 100 do
				State.Next()
				Steps += 1
			end

			t.expect(#State.Queue.Items).is(0)
			t.expect(Steps < 100).is(true)
		end)

		t.test("keeps a bounded number of events", function()
			local State = Setup()

			for Index = 1, Retry.MaximumItems + 5 do
				Retry.Push(State.Queue, `event {Index}`)
			end

			t.expect(#State.Queue.Items).is(Retry.MaximumItems)
			t.expect(State.Queue.Items[1].Body).is("event 6")
		end)
	end)
end
