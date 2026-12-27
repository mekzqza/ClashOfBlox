--!strict
-- หน้าต่าง Gems: ใช้ซื้ออะไรได้ และเติมด้วย Robux
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local GemShop = require(ReplicatedStorage.Shared.GemShop)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local Ui = require(ReplicatedStorage.Utils.Ui)

local GemShopVisualize = {}
GemShopVisualize.__index = GemShopVisualize
function GemShopVisualize.new()
	local self = setmetatable({}, GemShopVisualize)
	self._PlayerDataController = nil
	self._prices = {} :: { [number]: number } -- Robux ตาม id สินค้า
	return self
end

function GemShopVisualize:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
end

-- ของที่ซื้อด้วย Gems; whyNot = ซื้อไม่ได้เพราะอะไร นอกจาก Gems ไม่พอ
local function offerCard(
	name: string,
	title: string,
	icon: string,
	price: number,
	info: string,
	whyNot: string?
): Ui.Card
	local offer = Ui.buy(nil, "Gems", price, function()
		EventBus:Emit(Events.C2S_BUY_WITH_GEMS, { Offer = name })
	end)
	return {
		Name = name,
		Title = title,
		Picture = { Icon = icon },
		Color = Ui.COLORS[name] or Ui.COLORS.Orange,
		Info = info,
		Amounts = if whyNot then nil else offer.Amounts,
		IsOff = whyNot ~= nil,
		WhyNot = whyNot or offer.WhyNot,
		OnClick = offer.OnClick,
	}
end

function GemShopVisualize:_cards(save: any): { Ui.Card }
	local cards: { Ui.Card } = {}
	for _, resource in { "Crystals", "Aethers" } do
		local amount, price = GemShop.Fill(save, resource)
		table.insert(
			cards,
			offerCard(
				resource,
				if amount > 0 then `+{Ui.number(amount)}` else "Storage full",
				resource,
				price,
				`Fills your {resource} storage.`,
				if amount == 0 then `Your {resource} storage is full` else nil
			)
		)
	end

	local shieldLeft = save.ShieldUntil - workspace:GetServerTimeNow()
	local isBeginner = RaidConfig.IsBeginner(save.Raids)
	local shield = GemShop.SHIELD
	table.insert(
		cards,
		offerCard(
			"Shield",
			if isBeginner
				then "Not needed yet"
				elseif shieldLeft > 0 then `{Ui.time(shieldLeft)} left`
				else `Shield {Ui.time(shield.Seconds)}`,
			"Shield",
			shield.Price,
			"Nobody can raid you. It ends when you raid someone.",
			if isBeginner
				then "You don't need a shield yet, nobody can raid you"
				elseif shieldLeft > 0 then "You already have a shield"
				else nil
		)
	)

	for _, product in GemShop.PRODUCTS do
		if product.Id == 0 then
			continue
		end
		local price = self._prices[product.Id]
		table.insert(cards, {
			Name = `Gems{product.Gems}`,
			Title = `{Ui.number(product.Gems)} Gems`,
			Picture = { Icon = "Gems" },
			Color = Ui.COLORS.Gems,
			Amounts = { { Text = if price then `{Ui.number(price)} Robux` else "Buy" } },
			OnClick = function()
				MarketplaceService:PromptProductPurchase(Players.LocalPlayer, product.Id)
			end,
		})
	end
	return cards
end

function GemShopVisualize:_rows(): { Ui.Row }
	local save: any = self._PlayerDataController:GetAll()
	if not save then
		return {}
	end
	return {
		{
			Picture = { Icon = "Gems" },
			Title = `You have {Ui.number(save.Gems)} Gems`,
			Text = "Gems finish buildings, upgrades and training at once. You get them for new levels, as daily rewards and for clearing trees and rocks.",
		},
		{ Cards = self:_cards(save) },
	}
end

-- ถามจากเครื่องผู้เล่น เพราะราคาของแต่ละคนไม่เท่ากัน; ถามไม่ได้ = ปุ่มเขียนว่า Buy, Roblox บอกราคาเองก่อนจ่าย
function GemShopVisualize:_loadPrices()
	for _, product in GemShop.PRODUCTS do
		if product.Id == 0 or self._prices[product.Id] then
			continue
		end
		task.spawn(function()
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfoAsync(product.Id, Enum.InfoType.Product)
			end)
			if ok then
				self._prices[product.Id] = info.PriceInRobux
				Ui.refresh()
			end
		end)
	end
end

function GemShopVisualize:Start()
	local window = Ui.window("Gems", function()
		return self:_rows()
	end)
	-- ปุ่ม + บนแถบ Gems (MainDisplayController)
	EventBus:On(Events.LOCAL_TOGGLE_UI, function(name: string)
		if name == "Gems" then
			self:_loadPrices()
			window.Toggle()
		end
	end)
end

return GemShopVisualize.new()
