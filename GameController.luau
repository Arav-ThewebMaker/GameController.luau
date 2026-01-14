-- GameController.lua

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")

local GameController = {}
GameController.__index = GameController

--// Simple Signal Implementation
local Signal = {}
Signal.__index = Signal

function Signal.new()
	local self = setmetatable({}, Signal)
	self._connections = {}
	return self
end

function Signal:Connect(fn)
	local connection = {Connected = true}
	self._connections[connection] = fn

	function connection:Disconnect()
		self.Connected = false
		self._connections = nil
	end

	return connection
end

function Signal:Fire(...)
	for connection, fn in pairs(self._connections) do
		if connection.Connected then
			task.spawn(fn, ...)
		end
	end
end

--// Player Profile Object
local PlayerProfile = {}
PlayerProfile.__index = PlayerProfile

function PlayerProfile.new(player)
	local self = setmetatable({}, PlayerProfile)

	self.Player = player
	self.Id = player.UserId
	self.Data = {
		Coins = 0,
		Level = 1,
		Experience = 0,
		Settings = {
			Music = true,
			Effects = true
		}
	}

	self.Changed = Signal.new()

	return self
end

function PlayerProfile:AddCoins(amount)
	self.Data.Coins += amount
	self.Changed:Fire("Coins", self.Data.Coins)
end

function PlayerProfile:AddXP(amount)
	self.Data.Experience += amount
	if self.Data.Experience >= 100 then
		self.Data.Experience = 0
		self.Data.Level += 1
		self.Changed:Fire("Level", self.Data.Level)
	end
	self.Changed:Fire("Experience", self.Data.Experience)
end

--// NPC Controller
local NPCController = {}
NPCController.__index = NPCController

function NPCController.new(model)
	local self = setmetatable({}, NPCController)

	self.Model = model
	self.Humanoid = model:FindFirstChildOfClass("Humanoid")
	self.Root = model:FindFirstChild("HumanoidRootPart")
	self.State = "Idle"

	return self
end

function NPCController:SetState(state)
	self.State = state
end

function NPCController:MoveTo(position)
	if not self.Humanoid then return end
	self:SetState("Moving")
	self.Humanoid:MoveTo(position)
	self.Humanoid.MoveToFinished:Wait()
	self:SetState("Idle")
end

--// GameController Constructor
function GameController.new()
	local self = setmetatable({}, GameController)

	self.PlayerProfiles = {}
	self.NPCs = {}
	self.Started = false

	self.PlayerAdded = Signal.new()
	self.PlayerRemoving = Signal.new()

	return self
end

--// Player Handling
function GameController:_onPlayerAdded(player)
	local profile = PlayerProfile.new(player)
	self.PlayerProfiles[player] = profile

	profile.Changed:Connect(function(key, value)
		print(player.Name, key, value)
	end)

	self.PlayerAdded:Fire(player, profile)
end

function GameController:_onPlayerRemoving(player)
	local profile = self.PlayerProfiles[player]
	if profile then
		self.PlayerProfiles[player] = nil
	end
	self.PlayerRemoving:Fire(player)
end

--// NPC Scanning
function GameController:_registerNPC(model)
	if self.NPCs[model] then return end
	self.NPCs[model] = NPCController.new(model)
end

function GameController:_scanNPCs()
	for _, npc in ipairs(CollectionService:GetTagged("NPC")) do
		self:_registerNPC(npc)
	end
end

--// Utility
function GameController:GetProfile(player)
	return self.PlayerProfiles[player]
end

function GameController:GetNPC(model)
	return self.NPCs[model]
end

--// Runtime Loop
function GameController:_heartbeat(dt)
	for _, npc in pairs(self.NPCs) do
		if npc.State == "Idle" and npc.Root then
			if math.random() < 0.01 then
				local offset = Vector3.new(
					math.random(-20,20),
					0,
					math.random(-20,20)
				)
				npc:MoveTo(npc.Root.Position + offset)
			end
		end
	end
end

--// Start Controller
function GameController:Start()
	if self.Started then return end
	self.Started = true

	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(self._onPlayerAdded, self, player)
	end

	Players.PlayerAdded:Connect(function(player)
		self:_onPlayerAdded(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		self:_onPlayerRemoving(player)
	end)

	self:_scanNPCs()

	CollectionService:GetInstanceAddedSignal("NPC"):Connect(function(instance)
		self:_registerNPC(instance)
	end)

	RunService.Heartbeat:Connect(function(dt)
		self:_heartbeat(dt)
	end)
end

--// Debug Helpers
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

--// Example Bootstrap
local Controller = GameController.new()
Controller:Start()

return Controller
