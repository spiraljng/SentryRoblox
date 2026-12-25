local Capture = require(script.Parent:WaitForChild("Capture"))
local Policy = require(script.Parent.Detection.Policy)
local Repeats = require(script.Parent.Detection.Repeats)
local Types = require(script.Parent:WaitForChild("Types"))

export type Options = {
	Levels: { string }?,
	IgnorePatterns: { string }?,
	SelfFilter: boolean?,
	RepeatLimit: number?,
	RepeatWindow: number?,
}

local DefaultLevels = { "MessageWarning" }

local LevelByMessageType: { [string]: Types.Level } = {
	MessageError = "error",
	MessageWarning = "warning",
	MessageInfo = "info",
	MessageOutput = "debug",
}

local function LogServiceMessageOut(Options: Options?): Types.Integration
	local Settings: Options = Options or {}
	local Levels: { string } = Settings.Levels or DefaultLevels
	local IgnorePatterns = Settings.IgnorePatterns or {}
	local SelfFilter = Settings.SelfFilter ~= false

	local function ShouldCapture(MessageType: Enum.MessageType): Types.Level?
		for _, Level in Levels do
			if MessageType.Name == Level then return LevelByMessageType[MessageType.Name] end
		end

		return nil
	end

	return {
		Name = "LogServiceMessageOut",
		Realm = "Shared",
		Setup = function(Context: Types.Context)
			local LogService = Context.Services.LogService
			local Clock = Context.Services.Clock or os.clock
			local Tracker = Repeats.new(Settings.RepeatLimit, Settings.RepeatWindow)

			local Connection = LogService.MessageOut:Connect(function(Message: string, MessageType: Enum.MessageType)
				local Level: Types.Level? = ShouldCapture(MessageType)

				if Level == nil then return end

				if SelfFilter and Capture.IsOwnOutput(Message) then return end

				if Capture.IsNoise(Message) then return end

				if Policy.MatchesAny(Message, IgnorePatterns) then return end

				if not Repeats.Allow(Tracker, Repeats.Key(Message), Clock()) then return end

				Context.Hub:CaptureMessage(Message, Level)
			end)

			return function()
				Connection:Disconnect()
			end
		end,
	}
end

return LogServiceMessageOut
