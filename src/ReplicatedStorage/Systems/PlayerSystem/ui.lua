---- services ----
local Replicated = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

---- requires ----
local Util = require(Replicated.modules.Util)
local Keys = require(Replicated.configs.Keys)
local dataKey = Keys.DataKey
local ClientData = require(Replicated.Systems.ClientData)

---- ui variables ----
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local Main = PlayerGui:WaitForChild("Main")
local Elements = Main:WaitForChild("Elements")

---- logic variables ----
local PlayerUi = {}
local cashText = Elements:FindFirstChild("cash")
local cashSubscription = nil

local function syncLegacyCashText()
	if not cashText or not cashText.Parent then
		return
	end

	cashText.Text = Util.FormatNumber(ClientData:GetOneData(dataKey.wins) or 0)
end

function PlayerUi.Init()
	syncLegacyCashText()
	if cashSubscription or not cashText then
		return
	end

	cashSubscription = ClientData:ObserveKeys({ dataKey.wins }, function()
		syncLegacyCashText()
	end)
end

function PlayerUi.AddExp(args) end

return PlayerUi
