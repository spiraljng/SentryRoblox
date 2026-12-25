return function(t)
	local Place = require("./Support/Place")

	local function Setup(Respond: () -> any): any
		local State = { Requests = {}, Delayed = {} }

		local World = Place.new({
			HttpService = {
				RequestAsync = function(_, Request)
					table.insert(State.Requests, Request)

					return Respond()
				end,
				JSONEncode = function()
					return "{}"
				end,
			},
			DateTime = {
				now = function()
					return {
						UnixTimestamp = 0,
						ToIsoDate = function()
							return "now"
						end,
					}
				end,
			},
			Task = {
				delay = function(_, Callback)
					table.insert(State.Delayed, Callback)
				end,
			},
		})

		State.Transport = World.Server.Require(World.Server.Root.Transport)
		State.Transport:Init({ DSN = "https://key@example.com/1" }, 7, "test")

		return State
	end

	t.describe("Transport", function()
		t.test("sends a failed event again", function()
			local Online = false
			local State = Setup(function()
				if not Online then error("offline") end

				return { StatusCode = 200, Success = true, Headers = {} }
			end)

			t.expect(State.Transport:CaptureEvent("{}", "id").Success).is(false)
			t.expect(#State.Delayed).is(1)

			Online = true
			State.Delayed[1]()

			t.expect(#State.Requests).is(2)
			t.expect(State.Requests[2].Body).is(State.Requests[1].Body)
			t.expect(#State.Delayed).is(1)
		end)

		t.test("does not retry a rejected event", function()
			local State = Setup(function()
				return { StatusCode = 400, Success = false, Headers = {} }
			end)

			State.Transport:CaptureEvent("{}", "id")

			t.expect(#State.Delayed).is(0)
		end)

		t.test("flushes waiting events on request", function()
			local Status = 503
			local State = Setup(function()
				return { StatusCode = Status, Success = Status == 200, Headers = {} }
			end)

			State.Transport:CaptureEvent("{}", "id")

			t.expect(State.Transport:Flush(1)).is(false)

			Status = 200

			t.expect(State.Transport:Flush(1)).is(true)
			t.expect(#State.Requests).is(3)
		end)
	end)
end
