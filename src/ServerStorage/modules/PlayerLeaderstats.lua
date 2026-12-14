local Replicated = game:GetService("ReplicatedStorage")

local Keys = require(Replicated.configs.Keys)

local PlayerLeaderstats = {}

function PlayerLeaderstats.Update(player: Player, updates: { [string]: any })
	local leaderstats = player:FindFirstChild("leaderstats")
	if not leaderstats then
		return
	end
	local wins = updates[Keys.DataKey.wins]
	if wins ~= nil then
		local cashValue = leaderstats:FindFirstChild("Cash")
		if cashValue and cashValue:IsA("IntValue") then
			cashValue.Value = math.floor(tonumber(wins) or 0)
		end
	end
end

function PlayerLeaderstats.Create(player: Player, data: { [string]: any })
	local existing = player:FindFirstChild("leaderstats")
	if existing then
		PlayerLeaderstats.Update(player, data)
		return existing
	end
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local cash = Instance.new("IntValue")
	cash.Name = "Cash"
	cash.Parent = leaderstats
	leaderstats.Parent = player
	PlayerLeaderstats.Update(player, data)
	return leaderstats
end

return PlayerLeaderstats
