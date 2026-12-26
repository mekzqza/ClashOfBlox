--!strict
-- ใช้ Gems ซื้อของ และเติม Gems ด้วย Robux (ราคาทั้งหมดอยู่ใน Shared/GemShop)
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local GemShop = require(ReplicatedStorage.Shared.GemShop)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)
local guard = IdempotentGuard.new("GemService")

local GemService = {}
GemService.__index = GemService
function GemService.new()
	local self = setmetatable({}, GemService)
	self._PlayerDataService = nil
	return self
end

local function tell(player: Player, text: string)
	EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = text })
end

-- ── จ่ายด้วย Gems: ชื่อตรงกับ enum Offer ของ C2S_BUY_WITH_GEMS ────
local Offers = {} :: { [string]: (data: any, player: Player) -> () }

local function fill(resource: string): (data: any, player: Player) -> ()
	return function(data: any, player: Player)
		local save = data:GetAll(player)
		if not save then
			return
		end
		local amount, price = GemShop.Fill(save, resource)
		if amount == 0 then
			tell(player, `Your {resource} storage is full`)
		elseif data:Spend(player, "Gems", price) then
			data:Increment(player, resource, amount)
		end
	end
end
Offers.Crystals = fill("Crystals")
Offers.Aethers = fill("Aethers")

function Offers.Shield(data: any, player: Player)
	local now = os.time()
	if RaidConfig.IsBeginner(data:Get(player, "Raids")) then
		tell(player, "You don't need a shield yet, nobody can raid you")
	elseif (data:Get(player, "ShieldUntil") or 0) > now then
		tell(player, "You already have a shield")
	elseif data:Spend(player, "Gems", GemShop.SHIELD.Price) then
		data:Set(player, "ShieldUntil", now + GemShop.SHIELD.Seconds)
		tell(player, "Nobody can raid you now. Raiding someone removes the shield")
	end
end

-- ── จ่ายด้วย Robux ───────────────────────────────────────────────

-- Roblox ส่งใบเสร็จใบเดิมมาซ้ำทุกครั้งที่เข้าเกมหรือซื้อเพิ่ม จนกว่าจะตอบ PurchaseGranted
-- ตอบแบบนั้นได้เมื่อของลงเซฟแล้วจริงๆ เท่านั้น ตอบไปก่อนแล้วเซิร์ฟเวอร์ล่ม = เงินหาย
function GemService:_processReceipt(receipt: { [string]: any }): Enum.ProductPurchaseDecision
	local gems = 0
	for _, product in GemShop.PRODUCTS do
		if product.Id == receipt.ProductId then
			gems = product.Gems
		end
	end
	if gems == 0 then
		warn(`[GemService] product {receipt.ProductId} is not in GemShop.PRODUCTS`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	local data = self._PlayerDataService
	if player and data:WaitForData(player):await() and data:GrantOnce(player, receipt.PurchaseId, "Gems", gems) then
		tell(player, `+{gems} Gems. Thank you!`)
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

function GemService:Init()
	if not guard:MarkInitialized() then
		return
	end
	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")

	-- ตั้งตั้งแต่ Init: ถ้าไม่มีใครรับ Roblox ถือว่าส่งของแล้ว; ทั้งเกมตั้งได้ที่เดียว
	MarketplaceService.ProcessReceipt = function(receipt)
		return self:_processReceipt(receipt)
	end
end

function GemService:Start()
	if not guard:MarkStarted() then
		return
	end

	EventBus:On(Events.C2S_BUY_WITH_GEMS, function(data)
		Offers[data.Offer](self._PlayerDataService, data.Player)
	end)
end

return GemService
