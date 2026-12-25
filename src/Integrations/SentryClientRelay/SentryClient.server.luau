local RunService = game:GetService("RunService")
local ScriptContext = game:GetService("ScriptContext")
local LogService = game:GetService("LogService")

local Capture = require(script.Parent.Parent:WaitForChild("Capture"))
local Allowlist = require(script.Parent.Parent.Detection.Allowlist)
local Noise = require(script.Parent.Parent.Detection.Noise)

if not RunService:IsClient() then return end

local Allow: { Allowlist.Rule } = table.freeze({})

local Relay = script.Parent:WaitForChild("RemoteEvent", 30)

if Relay == nil then return end

(Relay :: RemoteEvent).OnClientEvent:Connect(function(Payload: any)
	if type(Payload) ~= "table" or Payload.kind ~= "config" then return end

	local Rules = Noise.Compile(Payload)

	if Rules ~= nil then Noise.Use(Rules) end

	Allow = Allowlist.Compile(Payload.allow)
end)

pcall(function()
	(Relay :: RemoteEvent):FireServer({ kind = "config" })
end)

local function Forward(Event: any, TracebackText: string?): ()
	pcall(function()
		(Relay :: RemoteEvent):FireServer({
			event = Event,
			traceback = TracebackText,
		})
	end)
end

ScriptContext.Error:Connect(function(Message: string, TracebackText: string, Origin: any)
	local Event = Capture.Error(Message, TracebackText, Origin, game)

	if Event == nil then return end

	Forward(Event, TracebackText)
end)

LogService.MessageOut:Connect(function(Message: string, MessageType: Enum.MessageType)
	if MessageType ~= Enum.MessageType.MessageWarning then return end

	if Capture.IsOwnOutput(Message) then return end

	if Capture.IsNoise(Message) then return end

	if not Allowlist.Matches(Allow, Message) then return end

	Forward({
		message = {
			message = Message,
			formatted = Message,
		},
		level = "warning",
	})
end)
