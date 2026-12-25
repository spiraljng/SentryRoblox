local ClientReport = {}

ClientReport.Levels = {
	fatal = true,
	error = true,
	warning = true,
	info = true,
	debug = true,
}

local function RootOf(Path: string): string
	return string.match(Path, "^[^%.]*") or Path
end

function ClientReport.CheckFrames(Frames: { any }, IsGameRoot: (Name: string) -> boolean): (boolean, string?)
	local Located = 0

	for _, Frame in Frames do
		if Frame.Line == nil then continue end

		local Path = Frame.Path

		if Path == nil or Path == "" then return false, "unnamed_frame" end

		if not IsGameRoot(RootOf(Path)) then return false, "foreign_frame" end

		Located += 1
	end

	if Located == 0 then return false, "no_frames" end

	return true, nil
end

function ClientReport.Reduce(Event: any): any?
	local Level = if ClientReport.Levels[Event.level] then Event.level else nil
	local Exception = if Event.exception ~= nil then Event.exception[1] else nil

	if Exception ~= nil then
		if type(Exception.value) ~= "string" or string.match(Exception.value, "%S") == nil then return nil end

		return {
			level = Level or "error",
			exception = {
				{
					type = "Error",
					value = Exception.value,
					mechanism = {
						type = "generic",
						handled = false,
					},
				},
			},
		}
	end

	local Message = if Event.message ~= nil then Event.message.message else nil

	if type(Message) ~= "string" or string.match(Message, "%S") == nil then return nil end

	return {
		level = Level or "warning",
		message = {
			message = Message,
			formatted = Message,
		},
	}
end

return table.freeze(ClientReport)
