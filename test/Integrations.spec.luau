return function(t)
	local Place = require("./Support/Place")

	local GameTrace = "ReplicatedStorage.Client.Shop, line 12 - function Buy"

	local function Relayed(IntegrationOptions: any?): any
		local World = Place.new({ SdkOptions = { ClientWarnings = { Allow = { "Allowed" } } } })

		World.Setup("StackProcessor")
		World.Setup("SentryClientRelay", IntegrationOptions)

		return World
	end

	local function Send(World: any, Value: string?, Trace: string?, Extra: any?): ()
		local Event: any = { level = "error", exception = { { type = "Error", value = Value } } }

		for Key, Inner in Extra or {} do
			Event[Key] = Inner
		end

		World.Remote:FireServer({ event = Event, traceback = Trace })
	end

	t.describe("SentryClientRelay", function()
		t.test("carries a client error from the client to the server", function()
			local World = Relayed()
			World.StartClient()

			World.Client.Services.ScriptContext.Error:Fire(
				"ReplicatedStorage.Client.Shop:12: out of stock",
				GameTrace,
				Place.Origin("ReplicatedStorage.Client.Shop")
			)

			t.expect(#World.Captured).is(1)
			t.expect(World.Texts()[1]).is("out of stock")
			t.expect(World.Captured[1].exception[1].stacktrace.frames[1].filename).is("ReplicatedStorage.Client.Shop")
		end)

		t.test("does not send errors from injected origins", function()
			local World = Relayed()
			World.StartClient()

			local Error = World.Client.Services.ScriptContext.Error

			Error:Fire("boom", GameTrace, nil)
			Error:Fire("boom", GameTrace, Place.Origin("Loose"))
			Error:Fire("boom", GameTrace, Place.Origin("CoreGui.Hub"))
			Error:Fire("boom", "Infinite Yield, line 4", Place.Origin("ReplicatedStorage.Client.Shop"))
			Error:Fire("boom", `{GameTrace}\n, line 8343`, Place.Origin("ReplicatedStorage.Client.Shop"))

			t.expect(#World.Captured).is(0)
		end)

		t.test("sends only allowed client warnings", function()
			local World = Relayed()
			World.StartClient()

			local Output = World.Client.Services.LogService.MessageOut
			local Warning = World.Enum.MessageType.MessageWarning

			Output:Fire("Allowed warning", Warning)
			Output:Fire("Hub loaded", Warning)
			Output:Fire("Allowed print", World.Enum.MessageType.MessageOutput)
			Output:Fire("[SentryRoblox] Allowed", Warning)

			t.expect(#World.Captured).is(1)
			t.expect(World.Texts()[1]).is("Allowed warning")
		end)

		t.test("drops forged reports", function()
			local World = Relayed()

			Send(World, "no traceback")
			Send(World, "blank traceback", " ")
			Send(World, "named chunk", "Infinite Yield, line 4")
			Send(World, "nameless frame", `{GameTrace}\n, line 8343`)
			Send(World, "mixed frames", `{GameTrace}\nHub, line 3`)
			Send(World, "core frame", "CoreGui.Hub, line 2")
			Send(World, nil, GameTrace)
			World.Remote:FireServer({ event = { message = { message = "not allowed" } } })

			t.expect(#World.Captured).is(0)
		end)

		t.test("strips what the client half never sends", function()
			local World = Relayed()

			Send(World, "boom", GameTrace, { tags = { a = "b" }, fingerprint = { a = "b" } })
			World.Remote:FireServer({ event = { message = { message = "Allowed", formatted = "spam" } } })

			t.expect(World.Captured[1].tags).is(nil)
			t.expect(World.Captured[1].fingerprint).is(nil)
			t.expect(World.Texts()[2]).is("Allowed")
		end)

		t.test("survives malformed packets", function()
			local World = Relayed()

			for _, Payload in
				{
					false,
					"text",
					{},
					{ event = "text" },
					{ event = { exception = { bad = { value = "x" } } }, traceback = GameTrace },
					{ event = { exception = { 1, 2 } }, traceback = GameTrace },
					{ event = { message = { bad = 1 } } },
				} :: { any }
			do
				World.Remote:FireServer(Payload)
			end

			t.expect(#World.Captured).is(0)
		end)

		t.test("limits each player", function()
			local World = Relayed({ Burst = 3 })

			for _ = 1, 10 do
				Send(World, "boom", GameTrace)
			end

			t.expect(#World.Captured).is(3)
		end)

		t.test("can keep foreign frames", function()
			local World = Relayed({ RejectForeignFrames = false })

			Send(World, "boom", "Infinite Yield, line 4")

			t.expect(#World.Captured).is(1)
		end)
	end)

	t.describe("Blocklist", function()
		local Rules = { { Id = "backpack", Match = "Backpack is not", Type = "substring" } }

		t.test("applies ExtraRules on the server and on clients", function()
			local World = Relayed()
			World.Setup("ScriptContextError")
			World.StartClient()
			World.Setup("Blocklist", { ExtraRules = Rules })

			local Origin = Place.Origin("ReplicatedStorage.Client.Shop")
			local Sent = 0

			World.Remote.OnServerEvent:Connect(function()
				Sent += 1
			end)

			World.Server.Services.ScriptContext.Error:Fire("Backpack is not here", GameTrace, Origin)
			World.Client.Services.ScriptContext.Error:Fire("Backpack is not here", GameTrace, Origin)

			t.expect(#World.Captured).is(0)
			t.expect(Sent).is(0)
		end)

		t.test("lets ExtraRules replace a built-in rule", function()
			local World = Place.new()
			World.Setup("ScriptContextError")
			World.Setup("Blocklist", {
				ExtraRules = { { Id = "infinite-yield", Match = "never matches", Type = "substring" } },
			})

			World.Server.Services.ScriptContext.Error:Fire(
				"Infinite yield possible on X",
				GameTrace,
				Place.Origin("ReplicatedStorage.Client.Shop")
			)

			t.expect(#World.Captured).is(1)
		end)
	end)

	t.describe("server capture", function()
		t.test("limits a looping error", function()
			local World = Place.new()
			World.Setup("ScriptContextError")

			for _ = 1, 40 do
				World.Server.Services.ScriptContext.Error:Fire(
					"boom",
					"ServerScriptService.Main, line 3",
					Place.Origin("ServerScriptService.Main")
				)
			end

			t.expect(#World.Captured).is(10)
		end)

		t.test("captures warnings but not its own output", function()
			local World = Place.new()
			World.Setup("LogServiceMessageOut")

			local Output = World.Server.Services.LogService.MessageOut
			local Warning = World.Enum.MessageType.MessageWarning

			Output:Fire("careful", Warning)
			Output:Fire("[SentryRoblox] careful", Warning)
			Output:Fire("Infinite yield possible on X", Warning)

			t.expect(#World.Captured).is(1)
			t.expect(World.Texts()[1]).is("careful")
		end)
	end)

	t.describe("TrackSessions", function()
		local function Started(Studio: boolean, IntegrationOptions: any?): boolean
			local World = Place.new({ Studio = Studio, SdkOptions = { SendStudioEvents = false } })

			return World.Setup("TrackSessions", IntegrationOptions) ~= nil
		end

		t.test("stays off in Studio unless asked", function()
			t.expect(Started(true)).is(false)
			t.expect(Started(true, { TrackStudio = true })).is(true)
			t.expect(Started(false)).is(true)
		end)
	end)
end
