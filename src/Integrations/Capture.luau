local Noise = require(script.Parent.Detection.Noise)
local Policy = require(script.Parent.Detection.Policy)

local Capture = {}

local LocationPrefix = "^[^:]+:%d+: (.+)$"
local SelfPattern = "[SentryRoblox]"

function Capture.Error(Message: string, TracebackText: string, Origin: any, Root: any, Filter: any?): any?
	if not Policy.Decide(Origin, TracebackText, Root, Filter) then return nil end

	if Noise.IsBlocked(Message) ~= nil or Noise.IsBlocked(TracebackText) ~= nil then return nil end

	return {
		level = "error",
		exception = {
			{
				type = "Error",
				value = string.match(Message, LocationPrefix) or Message,
				mechanism = {
					type = "generic",
					handled = false,
				},
			},
		},
	}
end

function Capture.IsOwnOutput(Message: string): boolean
	return string.find(Message, SelfPattern, 1, true) ~= nil
end

function Capture.IsNoise(Message: string): boolean
	return Policy.IsInternalText(Message) or Noise.IsBlocked(Message) ~= nil
end

return table.freeze(Capture)
