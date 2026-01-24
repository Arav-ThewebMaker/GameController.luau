--========================================================--
-- GameController.lua
-- Central gameplay controller responsible for:
--  • Player lifecycle and data
--  • NPC registration and behavior
--  • Game-wide runtime loops
--========================================================--

--// Roblox Services
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")

--========================================================--
-- GameController Class Definition
-- Acts as the root manager tying all subsystems together
--========================================================--
local GameController = {}
GameController.__index = GameController

--========================================================--
-- Simple Signal System
-- Used instead of BindableEvents for:
--  • Lightweight callbacks
--  • Better control and readability
--========================================================--
local Signal = {}
Signal.__index = Signal

function Signal.new()
	local self = setmetatable({}, Signal)

	-- Stores connections as keys to allow fast removal
	self._connections = {}

	return self
end

function Signal:Connect(fn)
	-- Each connection tracks its own active state
	local connection = {
		Connected = true,
		Signal = self
	}

	self._connections[connection] = fn

	-- Properly disconnects without destroying the signal
	function connection:Disconnect()
		if not self.Connected then return end
		self.Connected = false
		self.Signal._connections[self] = nil
	end

	return connection
end

function Signal:Fire(...)
	-- Fire callbacks asynchronously to avoid blocking logic
	for connection, fn in pairs(self._connections) do
		if connection.Connected then
			task.spawn(fn, ...)
		end
	end
end

--========================================================--
-- PlayerProfile Object
-- Represents persistent gameplay data for a single player
--========================================================--
local PlayerProfile = {}
PlayerProfile.__index = PlayerProfile

function PlayerProfile.new(player)
	local self = setmetatable({}, PlayerProfile)

	-- Core identity
	self.Player = player
	self.Id = player.UserId

	-- All player-related data lives here
	self.Data = {
		Coins = 0,
		Level = 1,
		Experience = 0,

		-- Nested settings allow future expansion
		Settings = {
			Music = true,
			Effects = true
		}
	}

	-- Fired whenever any data value changes
	self.Changed = Signal.new()

	return self
end

-- Adds currency and notifies listeners
function PlayerProfile:AddCoins(amount)
	self.Data.Coins += amount
	self.Changed:Fire("Coins", self.Data.Coins)
end

-- Adds XP and handles level-up logic
function PlayerProfile:AddXP(amount)
	self.Data.Experience += amount

	-- Simple level threshold system
	if self.Data.Experience >= 100 then
		self.Data.Experience = 0
		self.Data.Level += 1
		self.Changed:Fire("Level", self.Data.Level)
	end

	self.Changed:Fire("Experience", self.Data.Experience)
end

--========================================================--
-- NPC Controller
-- Encapsulates behavior and state for a single NPC model
--========================================================--
local NPCController = {}
NPCController.__index = NPCController

function NPCController.new(model)
	local self = setmetatable({}, NPCController)

	self.Model = model
	self.Humanoid = model:FindFirstChildOfClass("Humanoid")
	self.Root = model:FindFirstChild("HumanoidRootPart")

	-- State machine allows predictable behavior transitions
	self.State = "Idle"

	return self
end

function NPCController:SetState(state)
	self.State = state
end

-- Moves NPC asynchronously so game loop never blocks
function NPCController:MoveTo(position)
	if not self.Humanoid then return end

	self:SetState("Moving")
	self.Humanoid:MoveTo(position)

	-- Use event instead of Wait() to prevent yielding Heartbeat
	task.spawn(function()
		self.Humanoid.MoveToFinished:Wait()
		self:SetState("Idle")
	end)
end

--========================================================--
-- GameController Constructor
-- Initializes runtime state and public signals
--========================================================--
function GameController.new()
	local self = setmetatable({}, GameController)

	-- Active player profiles (Player -> Profile)
	self.PlayerProfiles = {}

	-- Registered NPCs (Model -> NPCController)
	self.NPCs = {}

	self.Started = false

	-- External-facing lifecycle signals
	self.PlayerAdded = Signal.new()
	self.PlayerRemoving = Signal.new()

	return self
end

--========================================================--
-- Player Lifecycle Handling
--========================================================--
function GameController:_onPlayerAdded(player)
	-- Create and store profile
	local profile = PlayerProfile.new(player)
	self.PlayerProfiles[player] = profile

	-- Debug listener for data changes
	profile.Changed:Connect(function(key, value)
		print("[PROFILE]", player.Name, key, value)
	end)

	self.PlayerAdded:Fire(player, profile)
end

function GameController:_onPlayerRemoving(player)
	-- Clean up references to avoid memory leaks
	self.PlayerProfiles[player] = nil
	self.PlayerRemoving:Fire(player)
end

--========================================================--
-- NPC Registration & Scanning
--========================================================--
function GameController:_registerNPC(model)
	if self.NPCs[model] then return end
	self.NPCs[model] = NPCController.new(model)
end

function GameController:_scanNPCs()
	-- Automatically finds all NPC-tagged models
	for _, npc in ipairs(CollectionService:GetTagged("NPC")) do
		self:_registerNPC(npc)
	end
end

--========================================================--
-- Utility Accessors
--========================================================--
function GameController:GetProfile(player)
	return self.PlayerProfiles[player]
end

function GameController:GetNPC(model)
	return self.NPCs[model]
end

--========================================================--
-- Runtime Heartbeat Loop
-- Handles lightweight NPC autonomous behavior
--========================================================--
function GameController:_heartbeat(dt)
	for _, npc in pairs(self.NPCs) do
		if npc.State == "Idle" and npc.Root then
			-- Random idle wandering logic
			if math.random() < 0.01 then
				local offset = Vector3.new(
					math.random(-20, 20),
					0,
					math.random(-20, 20)
				)

				npc:MoveTo(npc.Root.Position + offset)
			end
		end
	end
end

--========================================================--
-- Start Controller
-- Binds events and activates runtime systems
--========================================================--
function GameController:Start()
	if self.Started then return end
	self.Started = true

	-- Register players already in the server
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(self._onPlayerAdded, self, player)
	end

	-- Listen for future joins/leaves
	Players.PlayerAdded:Connect(function(player)
		self:_onPlayerAdded(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		self:_onPlayerRemoving(player)
	end)

	-- NPC discovery
	self:_scanNPCs()

	CollectionService:GetInstanceAddedSignal("NPC"):Connect(function(instance)
		self:_registerNPC(instance)
	end)

	-- Main update loop
	RunService.Heartbeat:Connect(function(dt)
		self:_heartbeat(dt)
	end)
end

--========================================================--
-- Debugging Utility
-- Returns a JSON snapshot of the entire game state
--========================================================--
function GameController:DumpState()
	local snapshot = {
		Players = {},
		NPCs = {}
	}

	for player, profile in pairs(self.PlayerProfiles) do
		snapshot.Players[player.Name] = profile.Data
	end

	for model, npc in pairs(self.NPCs) do
		snapshot.NPCs[model.Name] = npc.State
	end

	return HttpService:JSONEncode(snapshot)
end

--========================================================--
-- Bootstrap
--========================================================--
local Controller = GameController.new()
Controller:Start()

return Controller
