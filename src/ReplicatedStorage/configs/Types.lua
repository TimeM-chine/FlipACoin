--[[
--Author: TimeM_chine
--Created Date: Wed Feb 21 2024
--Description: Types.lua
--Last Modified: 2024-02-21 11:05:00
--]]

local Types = {}

export type InternalSender = number

export type RemoteEnvelope = {
	sysName: string,
	funName: string,
}

export type RemoteMethodDirection = "ClientToServer" | "ServerToClient"
export type RemoteMethodList = { string }
export type RemoteMethods = {
	ClientToServer: RemoteMethodList,
	ServerToClient: RemoteMethodList,
}

-- Explicit systems provide RemoteMethods. Compatibility systems are limited by
-- SystemMgr's named legacy registry and intentionally omit the field.
export type CompatibilityRemoteSystem = {
	localOnlyMethods: { string },
}
export type ExplicitRemoteSystem = {
	localOnlyMethods: { string },
	RemoteMethods: RemoteMethods,
}

export type PackedArguments = {
	[number]: any,
	n: number,
}

-- Internal calls carry SENDER, while Roblox injects Player for client requests.
-- Client presentations retain the two legacy nil slots before their payload.
export type InternalSystemMethod = (self: any, sender: InternalSender, player: Player?, ...any) -> ...any
export type ClientRequestMethod = (self: any, player: Player, explicitPlayer: nil, ...any) -> ...any
export type ClientPresentationMethod = (self: any, sender: nil, player: nil, ...any) -> ...any

export type ServerToClientMethod = (self: any, player: Player, ...any) -> ()
export type ServerToAllClientsMethod = (self: any, ...any) -> ()
export type ClientToServerMethod = (self: any, ...any) -> ()

export type ClientBridge = { [string]: ServerToClientMethod }
export type AllClientsBridge = { [string]: ServerToAllClientsMethod }
export type ServerBridge = { [string]: ClientToServerMethod }

export type InternalLifecycleMethod = (self: any, sender: InternalSender, player: Player, ...any) -> ...any
export type ClientLifecyclePresentationMethod = (self: any, sender: nil, player: nil, ...any) -> ...any
export type LifecycleMethod = InternalLifecycleMethod & ClientLifecyclePresentationMethod
export type SystemLoadState = "not_started" | "initializing" | "ready" | "failed"

Types.mt = {
	__index = function(t, key)
		if type(key) == "string" then
			local defaultFunc = function(...)
				local args = { ... }
				table.insert(t.pendingCalls, {
					functionName = key,
					args = args,
				})
				return nil
			end
			rawset(t, key, defaultFunc) -- 将默认函数存入原表，避免重复触发__index
			return defaultFunc
		end
		return nil
	end,
}

export type StudioTestBridgeContext = "server" | "client"
export type StudioTestBridgeRequest = {
	target: StudioTestBridgeContext,
	player: Player?,
	-- Either system+method, or helper (callModule | click | getData | setData).
	system: string?,
	method: string?,
	helper: string?,
	args: PackedArguments,
	injectSender: boolean?,
	timeoutSeconds: number?,
}
export type StudioTestBridgeWireRequest = {
	kind: "request",
	requestId: string,
	sourceContext: StudioTestBridgeContext,
	targetContext: StudioTestBridgeContext,
	playerUserId: number?,
	system: string?,
	method: string?,
	helper: string?,
	args: PackedArguments,
	argCount: number,
	injectSender: boolean,
	timeoutSeconds: number,
}
export type StudioTestBridgeResult = {
	ok: boolean,
	values: PackedArguments,
	error: string?,
	traceback: string?,
	context: StudioTestBridgeContext,
}

return Types
