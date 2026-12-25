export type Item = {
	Body: string,
	EventId: string?,
	QueuedAt: number,
}

export type Hooks = {
	Send: (Item: Item) -> boolean,
	Schedule: (Delay: number, Callback: () -> ()) -> (),
	Clock: () -> number,
}

export type Queue = {
	Items: { Item },
	Delay: number,
	Scheduled: boolean,
	Hooks: Hooks,
}

local Retry = {}

Retry.FirstDelay = 5
Retry.MaximumDelay = 120
Retry.MaximumAge = 600
Retry.MaximumItems = 50

function Retry.IsTransient(StatusCode: number): boolean
	return StatusCode == 408 or StatusCode >= 500
end

function Retry.new(Hooks: Hooks): Queue
	return {
		Items = {},
		Delay = Retry.FirstDelay,
		Scheduled = false,
		Hooks = Hooks,
	}
end

local function Remove(Queue: Queue, Item: Item): ()
	local Index = table.find(Queue.Items, Item)

	if Index ~= nil then table.remove(Queue.Items, Index) end
end

local function DropExpired(Queue: Queue): ()
	local Now = Queue.Hooks.Clock()

	for Index = #Queue.Items, 1, -1 do
		if Now - Queue.Items[Index].QueuedAt > Retry.MaximumAge then table.remove(Queue.Items, Index) end
	end
end

function Retry.Drain(Queue: Queue, Deadline: number?): boolean
	DropExpired(Queue)

	while Queue.Items[1] ~= nil do
		if Deadline ~= nil and Queue.Hooks.Clock() >= Deadline then return false end

		local Item = Queue.Items[1]

		local Sent = Queue.Hooks.Send(Item)

		Remove(Queue, Item)

		if not Sent then
			if #Queue.Items < Retry.MaximumItems then table.insert(Queue.Items, Item) end

			return false
		end
	end

	return true
end

local function Schedule(Queue: Queue): ()
	if Queue.Scheduled then return end

	Queue.Scheduled = true

	Queue.Hooks.Schedule(Queue.Delay, function()
		local Success, Drained = pcall(Retry.Drain, Queue)

		Queue.Scheduled = false

		if Success and Drained then
			Queue.Delay = Retry.FirstDelay
		else
			Queue.Delay = math.min(Queue.Delay * 2, Retry.MaximumDelay)
		end

		if #Queue.Items > 0 then Schedule(Queue) end
	end)
end

function Retry.Push(Queue: Queue, Body: string, EventId: string?): ()
	while #Queue.Items >= Retry.MaximumItems do
		table.remove(Queue.Items, 1)
	end

	table.insert(Queue.Items, { Body = Body, EventId = EventId, QueuedAt = Queue.Hooks.Clock() })

	Schedule(Queue)
end

return table.freeze(Retry)
