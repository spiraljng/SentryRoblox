local Capture = require(script.Parent:WaitForChild("Capture"))
local Policy = require(script.Parent.Detection.Policy)
local Repeats = require(script.Parent.Detection.Repeats)
local Types = require(script.Parent:WaitForChild("Types"))

export type Options = {
	Filter: any?,
	ExtraInternalPatterns: { string }?,
	RejectTraceless: boolean?,
	RepeatLimit: number?,
	RepeatWindow: number?,
}

local function ScriptContextError(Options: Options?): Types.Integration
	local Settings: Options = Options or {}

	return {
		Name = "ScriptContextError",
		Realm = "Shared",
		Setup = function(Context: Types.Context)
			local ScriptContext = Context.Services.ScriptContext
			local Root = Context.Services.Game

			local Filter = table.clone(Policy.Defaults)

			if Settings.Filter ~= nil then
				for Key, Value in Settings.Filter do
					Filter[Key] = Value
				end
			end

			if Settings.RejectTraceless ~= nil then Filter.RejectTraceless = Settings.RejectTraceless end

			local Clock = Context.Services.Clock or os.clock
			local Tracker = Repeats.new(Settings.RepeatLimit, Settings.RepeatWindow)

			local ExtraPatterns = Settings.ExtraInternalPatterns

			local Connection = ScriptContext.Error:Connect(function(Message: string, TracebackText: string, Origin: any)
				if ExtraPatterns ~= nil and Policy.MatchesAny(Message, ExtraPatterns) then return end

				local Event = Capture.Error(Message, TracebackText, Origin, Root, Filter)

				if Event == nil then return end

				if not Repeats.Allow(Tracker, Repeats.Key(Message, TracebackText), Clock()) then return end

				Context.Hub:CaptureEvent(Event, {
					traceback = TracebackText,
					origin = Origin,
					message = Message,
				})
			end)

			return function()
				Connection:Disconnect()
			end
		end,
	}
end

return ScriptContextError
