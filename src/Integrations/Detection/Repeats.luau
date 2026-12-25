export type Entry = {
	StartedAt: number,
	Count: number,
}

export type Tracker = {
	Limit: number,
	Window: number,
	Size: number,
	Entries: { [string]: Entry },
}

local Repeats = {}

Repeats.DefaultLimit = 10
Repeats.DefaultWindow = 60
Repeats.MaximumKeys = 512

function Repeats.new(Limit: number?, Window: number?): Tracker
	return {
		Limit = Limit or Repeats.DefaultLimit,
		Window = Window or Repeats.DefaultWindow,
		Size = 0,
		Entries = {},
	}
end

function Repeats.Key(Message: string, TracebackText: string?): string
	if TracebackText ~= nil and string.match(TracebackText, "%S") ~= nil then return TracebackText end

	return (string.gsub(Message, "%d+", "#"))
end

function Repeats.Allow(Tracker: Tracker, Key: string, Now: number): boolean
	local Entry = Tracker.Entries[Key]

	if Entry ~= nil and Now - Entry.StartedAt < Tracker.Window then
		Entry.Count += 1

		return Entry.Count <= Tracker.Limit
	end

	if Entry == nil then
		if Tracker.Size >= Repeats.MaximumKeys then
			table.clear(Tracker.Entries)
			Tracker.Size = 0
		end

		Tracker.Size += 1
	end

	Tracker.Entries[Key] = { StartedAt = Now, Count = 1 }

	return Tracker.Limit >= 1
end

return table.freeze(Repeats)
