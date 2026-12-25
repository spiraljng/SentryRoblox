local Allowlist = require(script.Parent.Detection.Allowlist)
local ClientReport = require(script.Parent.Detection.ClientReport)
local Noise = require(script.Parent.Detection.Noise)
local Policy = require(script.Parent.Detection.Policy)
local Traceback = require(script.Parent.Detection.Traceback)
local Types = require(script.Parent:WaitForChild("Types"))
local Protocol = require(script:WaitForChild("Protocol"))

export type Options = {
	Burst: number?,
	Window: number?,
	MaximumStringLength: number?,
	MaximumFrames: number?,
	RejectForeignFrames: boolean?,
}

local function SentryClientRelay(Options: Options?): Types.Integration
	local Settings: Options = Options or {}

	return {
		Name = "SentryClientRelay",
		Realm = "Server",
		Setup = function(Context: Types.Context)
			local SdkOptions = Context.Options

			if SdkOptions ~= nil and SdkOptions.SendClientEvents == false then return nil end

			local Warnings = if SdkOptions ~= nil then SdkOptions.ClientWarnings else nil
			local Allow = Allowlist.Compile(if Warnings ~= nil then Warnings.Allow else nil)

			local Players = Context.Services.Players
			local Clock = Context.Services.Clock or os.clock

			local Existing = script:FindFirstChild("RemoteEvent")
			local Remote: RemoteEvent

			if Existing ~= nil and Existing:IsA("RemoteEvent") then
				Remote = Existing
			else
				Remote = Instance.new("RemoteEvent")
				Remote.Name = "RemoteEvent"
				Remote.Parent = script
			end

			local Limiter = Protocol.Limiter(Settings.Burst or 20, Settings.Window or 10)

			local Limits = {
				MaximumStringLength = Settings.MaximumStringLength,
				MaximumFrames = Settings.MaximumFrames,
			}

			local Game = Context.Services.Game

			local function IsGameRoot(Name: string): boolean
				return Game:FindFirstChild(Name) ~= nil
			end

			local function IsAcceptable(Clean: any): boolean
				if Policy.IsInternalText(Clean.traceback) then return false end
				if Noise.IsBlocked(Clean.traceback) ~= nil then return false end

				local Exceptions = Clean.event.exception

				if Exceptions ~= nil then
					if Settings.RejectForeignFrames ~= false then
						if not ClientReport.CheckFrames(Traceback.Parse(Clean.traceback), IsGameRoot) then
							return false
						end
					end

					for _, Exception in Exceptions do
						if Policy.IsInternalText(Exception.value) then return false end
						if Noise.IsBlocked(Exception.value) ~= nil then return false end
					end
				end

				local Message = Clean.event.message

				if Message ~= nil then
					if type(Message.message) ~= "string" then return false end
					if Policy.IsInternalText(Message.message) then return false end
					if Noise.IsBlocked(Message.message) ~= nil then return false end
					if not Allowlist.Matches(Allow, Message.message) then return false end
				end

				return true
			end

			local function Push(Player: Player?): ()
				local Payload = {
					kind = "config",
					schema = Noise.Schema,
					rules = Noise.Rules(),
					allow = Allow,
				}

				if Player ~= nil then
					Remote:FireClient(Player, Payload)
				else
					Remote:FireAllClients(Payload)
				end
			end

			local Unsubscribe = Noise.OnChange(function()
				Push(nil)
			end)

			local Connections = {}

			table.insert(
				Connections,
				Remote.OnServerEvent:Connect(function(Player: Player, Envelope: any)
					if not Protocol.Allow(Limiter, Player, Clock()) then return end

					if type(Envelope) == "table" and Envelope.kind == "config" then
						Push(Player)

						return
					end

					local Valid = Protocol.ValidateEnvelope(Envelope)

					if not Valid then return end

					local Clean = Protocol.SanitizeEnvelope(Envelope, Limits)

					Clean.event = ClientReport.Reduce(Clean.event)

					if Clean.event == nil or not IsAcceptable(Clean) then return end

					local Hub = Context.Hub:Clone()

					Hub:ConfigureScope(function(Scope: any)
						Scope.logger = "client"
						Scope:ClearBreadcrumbs()
						Scope:SetUser(Player)
					end)

					Hub:CaptureEvent(Clean.event, {
						traceback = Clean.traceback,
						client = true,
						thread_id = Player.UserId,
					})
				end)
			)

			table.insert(
				Connections,
				Players.PlayerRemoving:Connect(function(Player: Player)
					Protocol.Forget(Limiter, Player)
				end)
			)

			table.insert(
				Connections,
				Players.PlayerAdded:Connect(function(Player: Player)
					Push(Player)
				end)
			)

			return function()
				Unsubscribe()

				for _, Connection in Connections do
					Connection:Disconnect()
				end
			end
		end,
	}
end

return SentryClientRelay
