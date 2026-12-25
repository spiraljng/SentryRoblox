local fs = require("@lune/fs")
local luau = require("@lune/luau")

local Source = "src"

local Place = {}

function Place.Signal(): any
	local Listeners = {}

	return {
		Connect = function(_, Listener)
			table.insert(Listeners, Listener)

			return {
				Disconnect = function()
					local Index = table.find(Listeners, Listener)

					if Index ~= nil then table.remove(Listeners, Index) end
				end,
			}
		end,
		Fire = function(_, ...)
			for _, Listener in table.clone(Listeners) do
				Listener(...)
			end
		end,
	}
end

local function Copy(Value: any): any
	if type(Value) ~= "table" then return Value end

	local Result = {}

	for Key, Inner in Value do
		Result[Key] = Copy(Inner)
	end

	return Result
end

local function Enums(): any
	return setmetatable({}, {
		__index = function(Kinds, Kind)
			local Items = setmetatable({}, {
				__index = function(Self, Name)
					local Item = { Name = Name, EnumType = Kind }
					rawset(Self, Name, Item)

					return Item
				end,
			})
			rawset(Kinds, Kind, Items)

			return Items
		end,
	})
end

function Place.Origin(FullName: string): any
	local Segments = string.split(FullName, ".")

	return {
		Name = Segments[#Segments],
		IsA = function()
			return false
		end,
		GetFullName = function()
			return FullName
		end,
	}
end

function Place.new(Options: any?): any
	local Settings = Options or {}
	local Enum = Enums()

	local Remote = {
		Name = "RemoteEvent",
		OnServerEvent = Place.Signal(),
		OnClientEvent = Place.Signal(),
		IsA = function()
			return true
		end,
	}

	local Player = { Name = "Bobby", UserId = 123456 }

	function Remote.FireServer(_, Payload)
		Remote.OnServerEvent:Fire(Player, Copy(Payload))
	end

	function Remote.FireClient(_, _, Payload)
		Remote.OnClientEvent:Fire(Copy(Payload))
	end

	function Remote.FireAllClients(_, Payload)
		Remote.OnClientEvent:Fire(Copy(Payload))
	end

	local function Realm(IsClient: boolean): any
		local Services: { [string]: any } = {
			RunService = {
				IsClient = function()
					return IsClient
				end,
				IsServer = function()
					return not IsClient
				end,
				IsStudio = function()
					return Settings.Studio == true
				end,
			},
			ScriptContext = { Error = Place.Signal() },
			LogService = { MessageOut = Place.Signal() },
			HttpService = Settings.HttpService or {
				RequestAsync = function()
					error("offline")
				end,
			},
			Players = {
				PlayerAdded = Place.Signal(),
				PlayerRemoving = Place.Signal(),
				GetPlayers = function()
					return { Player }
				end,
			},
		}

		local Roots = { Players = true, ReplicatedStorage = true, ServerScriptService = true, Workspace = true }

		local Game = {
			GetService = function(_, Name)
				return Services[Name]
			end,
			FindFirstChild = function(_, Name)
				return if Roots[Name] then {} else nil
			end,
			IsAncestorOf = function(_, Origin)
				return Roots[string.split(Origin:GetFullName(), ".")[1]] == true
			end,
		}

		local Cache: { [string]: any } = {}

		local function Node(Path: string, FullName: string, Parent: any?): any
			local Self = { Path = Path, Parent = Parent }

			function Self.WaitForChild(_, Name)
				return if Name == "RemoteEvent" then Remote else Self[Name]
			end

			function Self.FindFirstChild(_, Name)
				return if Name == "RemoteEvent" then Remote else nil
			end

			function Self.GetFullName()
				return FullName
			end

			return setmetatable(Self, {
				__index = function(_, Name)
					return Node(`{Path}/{Name}`, `{FullName}.{Name}`, Self)
				end,
			})
		end

		local Run: (Script: any, File: string) -> any

		local function Require(Script: any): any
			local Path = Script.Path

			if Cache[Path] == nil then
				Cache[Path] = Run(Script, if fs.isFile(`{Path}.luau`) then `{Path}.luau` else `{Path}/init.luau`)
			end

			return Cache[Path]
		end

		function Run(Script: any, File: string): any
			local Environment: { [string]: any } = {
				script = Script,
				require = Require,
				game = Game,
				Enum = Enum,
				DateTime = Settings.DateTime,
				task = Settings.Task or { spawn = function() end, delay = function() end, wait = function() end },
				print = function() end,
			}

			return luau.load(luau.compile(fs.readFile(File)), {
				debugName = File,
				environment = Environment,
			})()
		end

		return {
			Services = Services,
			Game = Game,
			Require = Require,
			Run = Run,
			Root = Node(Source, "ReplicatedStorage.SentryRoblox", nil),
		}
	end

	local Server = Realm(false)
	local Client = Realm(true)
	local Captured: { any } = {}
	local Processors: { any } = {}

	local Hub = {}

	function Hub.Clone()
		return Hub
	end

	function Hub.ConfigureScope() end

	function Hub.StartSession()
		table.insert(Captured, { session = true })
	end

	function Hub.CaptureEvent(_, Event, Hint)
		for _, Processor in Processors do
			Event = Processor(Event, Hint)

			if Event == nil then return end
		end

		table.insert(Captured, Event)
	end

	function Hub.CaptureMessage(_, Message, Level)
		Hub.CaptureEvent(nil, { level = Level, message = { message = Message, formatted = Message } })
	end

	local Context = {
		Realm = "Server",
		Hub = Hub,
		Options = Settings.SdkOptions or {},
		AddProcessor = function(Processor)
			table.insert(Processors, Processor)
		end,
		Services = {
			Game = Server.Game,
			Players = Server.Services.Players,
			HttpService = Server.Services.HttpService,
			ScriptContext = Server.Services.ScriptContext,
			LogService = Server.Services.LogService,
			RunService = Server.Services.RunService,
			Clock = function()
				return 0
			end,
		},
	}

	local Self = {
		Server = Server,
		Client = Client,
		Remote = Remote,
		Captured = Captured,
		Enum = Enum,
	}

	function Self.Setup(Name: string, IntegrationOptions: any?): (() -> ())?
		return Server.Require(Server.Root.Integrations[Name])(IntegrationOptions).Setup(Context)
	end

	function Self.StartClient(): ()
		local Script = Client.Root.Integrations.SentryClientRelay.SentryClient

		Client.Run(Script, `{Script.Path}.server.luau`)
	end

	function Self.Texts(): { string }
		local Texts = {}

		for _, Event in Captured do
			table.insert(Texts, if Event.exception then Event.exception[1].value else Event.message.formatted)
		end

		return Texts
	end

	return Self
end

return Place
