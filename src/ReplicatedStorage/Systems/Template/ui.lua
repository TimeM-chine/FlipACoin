---- services ----
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")

---- requires ----
local SystemMgr = require(Replicated.Systems.SystemMgr)
local ClientData = require(Replicated.Systems.ClientData)
local Keys = require(Replicated.configs.Keys)
local Textures = require(Replicated.configs.Textures)
local Presets = require(script.Parent.Presets)
local Util = require(Replicated.modules.Util)

---- ui variables ----
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local uiContainer = PlayerGui:FindFirstChild("UIRuntime") or PlayerGui:WaitForChild("Main")
local uiController = require(uiContainer:WaitForChild("uiController"))

---- logic variables ----

local TemplateUi = {}

function TemplateUi.Init() end

return TemplateUi
