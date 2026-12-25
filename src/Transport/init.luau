local HttpService = game:GetService("HttpService")

local Types = require(script.Parent:WaitForChild("Types"))
local Dsn = require(script:WaitForChild("Dsn"))
local RateLimit = require(script:WaitForChild("RateLimit"))
local Retry = require(script:WaitForChild("Retry"))

local HoldUntil = 0

export type Transport = Types.Transport & {
	BaseUrl: string?,
	AuthHeader: string?,
}

local Transport = {
	BaseUrl = nil,
	AuthHeader = nil,
} :: any

local function Failure(StatusCode: number, StatusMessage: string, Body: string?): any
	return {
		Body = Body or "",
		Headers = {},

		StatusCode = StatusCode,
		StatusMessage = StatusMessage,
		Success = false,
	}
end

local function RequestAsync(Request: { [string]: any }): any
	local Now = DateTime.now().UnixTimestamp

	if Now < HoldUntil then return Failure(429, "TooManyRequests") end

	local CallSuccess, Response = pcall(HttpService.RequestAsync, HttpService, Request)

	if not CallSuccess then
		local Failed = Failure(400, "RequestFailed", `{tostring(Response)}\n{debug.traceback()}`)
		Failed.Transient = true

		return Failed
	end

	HoldUntil = RateLimit.Resolve(Response.Headers, Response.StatusCode, Now) or 0

	return Response
end

function Transport.Init(self: Transport, Options: Types.Options, ProtocolVersion: number, Client: string): ()
	local Parsed, FailureReason = Dsn.Parse(Options.DSN or "", ProtocolVersion, Client)

	if Parsed == nil then error(`Invalid Sentry DSN: {FailureReason}`, 0) end

	self.BaseUrl = Parsed.BaseUrl
	self.AuthHeader = Parsed.AuthHeader
end

local function EncodeEnvelope(Header: { [string]: any }, Type: string, Payload: string): string
	local HeaderLine = HttpService:JSONEncode(Header)
	local ItemLine = HttpService:JSONEncode({
		type = Type,
		content_type = "application/json",
		length = #Payload,
	})

	return table.concat({ HeaderLine, ItemLine, Payload }, "\n")
end

local function PostEnvelope(BaseUrl: string, AuthHeader: string, Body: string): any
	return RequestAsync({
		Url = `{BaseUrl}envelope/`,
		Method = "POST",
		Headers = {
			["Content-Type"] = "application/x-sentry-envelope",
			["X-Sentry-Auth"] = AuthHeader,
		},

		Body = Body,
	})
end

local function PostEvent(EncodedPayload: string, EventId: string?): any
	local BaseUrl = Transport.BaseUrl
	local AuthHeader = Transport.AuthHeader

	if BaseUrl == nil or AuthHeader == nil then return Failure(0, "NotInitialised") end

	return PostEnvelope(
		BaseUrl,
		AuthHeader,
		EncodeEnvelope({
			event_id = EventId,
			sent_at = DateTime.now():ToIsoDate(),
		}, "event", EncodedPayload)
	)
end

local function IsTransient(Response: any): boolean
	return Response.Transient == true or Retry.IsTransient(Response.StatusCode)
end

local Pending = Retry.new({
	Send = function(Item: Retry.Item): boolean
		local Response = PostEvent(Item.Body, Item.EventId)

		return Response.StatusCode ~= 429 and not IsTransient(Response)
	end,
	Schedule = function(Delay: number, Callback: () -> ())
		task.delay(Delay, Callback)
	end,
	Clock = os.clock,
})

function Transport.CaptureEvent(_self: Transport, EncodedPayload: string, EventId: string?): any
	local Response = PostEvent(EncodedPayload, EventId)

	if IsTransient(Response) then Retry.Push(Pending, EncodedPayload, EventId) end

	return Response
end

function Transport.Flush(_self: Transport, Timeout: number?): boolean
	return Retry.Drain(Pending, os.clock() + (Timeout or 5))
end

function Transport.CaptureEnvelope(self: Transport, Payload: { [string]: any }): any
	local BaseUrl = self.BaseUrl
	local AuthHeader = self.AuthHeader

	if BaseUrl == nil or AuthHeader == nil then return Failure(0, "NotInitialised") end

	return PostEnvelope(
		BaseUrl,
		AuthHeader,
		EncodeEnvelope({
			event_id = HttpService:GenerateGUID(false),
			sent_at = DateTime.now():ToIsoDate(),
		}, "session", HttpService:JSONEncode(Payload))
	)
end

return Transport
