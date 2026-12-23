--!strict
--[[
    เชื่อม EventBus กับ Zap จากชื่อ event อย่างเดียว (อีกด้านของ ServerNetWorkHandler)
    - emit Events.C2S_* ที่ไหนก็ได้ = ส่งไป server
    - ฟัง Events.S2C_* ที่ไหนก็ได้ = ได้ข้อความจาก server
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Events: { [string]: string } = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local ZapClient: any = require(ReplicatedStorage.Shared.ZapClient)

local ClientNetworkController = {}

function ClientNetworkController:Init() end

function ClientNetworkController:Start()
	for _, event in Events do
		if string.sub(event, 1, 4) == "C2S_" then
			EventBus:On(event, function(data: any)
				ZapClient[event].Fire(data)
			end)
		end
	end

	ZapClient.ServerMessage.SetCallback(function(message: { Event: string, Data: any })
		EventBus:Emit(message.Event, message.Data)
	end)
end

return ClientNetworkController
