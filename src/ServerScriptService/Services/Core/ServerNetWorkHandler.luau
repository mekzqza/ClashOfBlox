--!strict
--[[
    เชื่อม Zap กับ EventBus จากชื่อ event อย่างเดียว เพิ่มข้อความใหม่จึงไม่ต้องแก้ไฟล์นี้
    - Events.C2S_* : Zap event ชื่อเดียวกัน → service ฟังชื่อนี้ได้เลย ใน data มี Player เพิ่มมา
    - Events.S2C_* : service emit พร้อม Player ที่จะส่งหา → ฝั่งผู้เล่นได้ event ชื่อเดียวกัน
]]
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events: { [string]: string } = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local ZapServer: any = require(ServerScriptService.Services.Core.ZapServer)
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)

local guard = IdempotentGuard.new("ServerNetWorkHandler")

local ServerNetWorkHandler = {}

function ServerNetWorkHandler:Init()
	if not guard:MarkInitialized() then
		return
	end
end

function ServerNetWorkHandler:Start()
	if not guard:MarkStarted() then
		return
	end

	for _, event in Events do
		if string.sub(event, 1, 4) == "C2S_" then
			ZapServer[event].SetCallback(function(player: Player, data: { [string]: any }?)
				local payload: { [string]: any } = table.clone(data or {} :: any)
				payload.Player = player
				EventBus:Emit(event, payload)
			end)
		elseif string.sub(event, 1, 4) == "S2C_" then
			EventBus:On(event, function(data: { [string]: any })
				local payload = table.clone(data)
				payload.Player = nil
				ZapServer.ServerMessage.Fire(data.Player, { Event = event, Data = payload })
			end)
		end
	end
end

return ServerNetWorkHandler
