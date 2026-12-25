return function(t)
	local ClientReport = require("../src/Integrations/Detection/ClientReport")
	local Traceback = require("../src/Integrations/Detection/Traceback")

	local Roots = { Players = true, ReplicatedStorage = true, Workspace = true }

	local function Check(Text: string?): (boolean, string?)
		return ClientReport.CheckFrames(Traceback.Parse(Text), function(Name)
			return Roots[Name] == true
		end)
	end

	t.describe("ClientReport.CheckFrames", function()
		t.test("keeps errors raised by game scripts", function()
			t.expect(Check("ReplicatedStorage.Client.Shop, line 12 - function Buy")).is(true)
			t.expect(Check("Players.Bob.PlayerScripts.Quests, line 229\nReplicatedStorage.Client.Shop, line 3"))
				.is(true)
			t.expect(Check("Stack Begin\nScript 'Workspace.Bob.Animate', Line 4\nStack End")).is(true)
		end)

		t.test("drops nameless frames", function()
			local Keep, Reason = Check("Players.Bob.PlayerScripts.Quests, line 229\n, line 8343")

			t.expect(Keep).is(false)
			t.expect(Reason).is("unnamed_frame")
		end)

		t.test("drops chunks loaded under a made-up name", function()
			for _, Text in
				{
					"Infinite Yield, line 40 - function execCmd",
					"ReplicatedStorage.Client.Shop, line 3\nInfinite Yield, line 40",
					'[string "local Players = game.Players"], line 1',
					"@hub.lua:12",
				}
			do
				local Keep, Reason = Check(Text)

				t.expect(Keep).is(false)
				t.expect(Reason).is("foreign_frame")
			end
		end)

		t.test("drops errors with no usable traceback", function()
			for _, Text in { "", "  \n", "forged text" } do
				local Keep, Reason = Check(Text)

				t.expect(Keep).is(false)
				t.expect(Reason).is("no_frames")
			end

			t.expect((Check(nil))).is(false)
		end)
	end)

	t.describe("ClientReport.Reduce", function()
		t.test("keeps only the fields the client half sends", function()
			local Event = ClientReport.Reduce({
				level = "error",
				exception = { { type = "Fake", value = "boom", stacktrace = { frames = {} } }, { value = "second" } },
				fingerprint = { a = "b" },
				tags = { biome = "volcano" },
			})

			t.expect(Event.exception[1].value).is("boom")
			t.expect(Event.exception[1].stacktrace).is(nil)
			t.expect(#Event.exception).is(1)
			t.expect(Event.fingerprint).is(nil)
			t.expect(Event.tags).is(nil)
		end)

		t.test("does not trust the formatted text or an unknown level", function()
			local Event = ClientReport.Reduce({
				level = "spam",
				message = { message = "allowed", formatted = "something else" },
			})

			t.expect(Event.message.formatted).is("allowed")
			t.expect(Event.level).is("warning")
		end)

		t.test("rejects empty events", function()
			t.expect(ClientReport.Reduce({ exception = {} })).is(nil)
			t.expect(ClientReport.Reduce({ exception = { {} } })).is(nil)
			t.expect(ClientReport.Reduce({ message = {} })).is(nil)
			t.expect(ClientReport.Reduce({ message = { message = " " } })).is(nil)
		end)
	end)
end
