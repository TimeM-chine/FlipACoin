local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SystemMgr = require(Replicated.Systems.SystemMgr)
local FirstPersonCamera = require(script.Parent:WaitForChild("Modules"):WaitForChild("FirstPersonCamera"))

FirstPersonCamera.Start()

local startSuccess, startError = SystemMgr.Start()
assert(startSuccess, startError)

if RunService:IsStudio() then
	local StudioTestBridge = require(Replicated.Systems.StudioTestBridge)
	StudioTestBridge.Install()
end
