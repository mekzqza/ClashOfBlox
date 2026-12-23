--!strict
--[[
    สำเนาเซฟของเราฝั่ง client แก้โดย server เท่านั้น
    ทุกครั้งที่ field ไหนเปลี่ยนจะ emit LOCAL_DATA_CHANGED { Key, Value } รวมถึงตอนโหลดครั้งแรก (มาครบทุก field)
    ผู้ใช้ข้อมูลจึงฟัง event เดียวพอ ไม่ต้องแยกกรณีโหลดครั้งแรก
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)

local PlayerDataController = {}
PlayerDataController.__index = PlayerDataController
function PlayerDataController.new()
	local self = setmetatable({}, PlayerDataController)
	self._cachedData = nil :: { [string]: any }?
	return self
end

-- nil = ยังไม่ได้เซฟจาก server หรือไม่มี key นี้; key ซ้อนได้ เช่น "PlayerBuildings.n5"
function PlayerDataController:Get(key: string): any?
	local value: any = self._cachedData
	for _, k in string.split(key, ".") do
		if type(value) ~= "table" then
			return nil
		end
		value = value[k]
	end
	return value
end

function PlayerDataController:GetAll(): { [string]: any }?
	return self._cachedData
end

function PlayerDataController:_set(key: string, value: any)
	local target: any = self._cachedData
	if not target then
		return -- เซฟทั้งก้อนที่กำลังจะมามีค่านี้อยู่แล้ว
	end

	local keys = string.split(key, ".")
	for i = 1, #keys - 1 do
		if type(target[keys[i]]) ~= "table" then
			target[keys[i]] = {}
		end
		target = target[keys[i]]
	end
	target[keys[#keys]] = value
	EventBus:Emit(Events.LOCAL_DATA_CHANGED, { Key = key, Value = value })
end

function PlayerDataController:Init()
	EventBus:On(Events.S2C_PLAYER_DATA_FIRST_LOAD, function(data)
		self._cachedData = data.Data
		for key, value in data.Data do
			EventBus:Emit(Events.LOCAL_DATA_CHANGED, { Key = key, Value = value })
		end
	end)

	EventBus:On(Events.S2C_PLAYER_DATA_UPDATE, function(data)
		self:_set(tostring(data.Key), data.Value)
	end)
end

return PlayerDataController.new()
