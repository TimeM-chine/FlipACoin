---- services ----
local ServerStorage = game:GetService("ServerStorage")

---- requires ----
local Sdk = ServerStorage.modules:WaitForChild("gameanalytics-sdk")
local Logger = require(Sdk.GameAnalytics.Logger)
local State = require(Sdk.GameAnalytics.State)

-- The SDK connects error and GamePass listeners while its root module loads.
-- Apply opt-outs synchronously so no production event can enter those paths first.
State.AutomaticSendBusinessEvents = false
State.ReportErrors = false
State.UseCustomUserId = false
Logger:setDebugLog(false)
Logger:setInfoLog(false)
Logger:setVerboseLog(false)

return require(Sdk)
