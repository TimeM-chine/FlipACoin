local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Keys = require(Replicated.configs.Keys)
local ScheduleModule = require(Replicated.modules.ScheduleModule)
local SystemMgr = require(Replicated.Systems.SystemMgr)
local PlayerServerClass = require(ServerStorage.classes.PlayerServerClass)
local BillboardManager = require(ServerStorage.modules.BillboardManager)
local GlobalDataModule = require(ServerStorage.modules.GlobalDataModule)

local dataKey = Keys.DataKey

local startSuccess, startError = SystemMgr.Start()
assert(startSuccess, startError)

GlobalDataModule.Init()
BillboardManager.initBillboard()

ScheduleModule.AddSchedule(60, function()
	BillboardManager.initBillboard()

	for _, player in Players:GetPlayers() do
		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			continue
		end

		local wins = playerIns:GetOneData(dataKey.wins)
		if wins then
			BillboardManager.savePlayerRankData(player.UserId, wins, "wins")
		end
	end
end)

if RunService:IsStudio() then
	local StudioTestBridge = require(Replicated.Systems.StudioTestBridge)
	StudioTestBridge.Install()
	require(ServerStorage.tests.SystemMgrRegression).Install()
end
