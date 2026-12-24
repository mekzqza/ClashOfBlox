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

local function buy(offer: string): () -> ()
	return function()
		EventBus:Emit(Events.C2S_BUY_WITH_GEMS, { Offer = offer })
	end
end

function GemShopVisualize:_rows(): { Ui.Row }
	local save: any = self._PlayerDataController:GetAll()
	if not save then
		return {}
	end
	local gems: number = save.Gems
	local rows: { Ui.Row } = {
		{ Text = `You have {Ui.number(gems)} Gems`, IsTitle = true },
		{
			Text = "Gems finish buildings, upgrades and training at once.\nYou get them for new levels and for clearing trees and rocks.",
		},
	}

	for _, resource in { "Crystals", "Aethers" } do
		local amount, price = GemShop.Fill(save, resource)
		table.insert(rows, {
			Picture = { Icon = if resource == "Crystals" then "💠" else "🔮" },
			Text = if amount > 0
				then `Fill your {resource} storage\n+{Ui.number(amount)} {resource}`
				else `Your {resource} storage is full`,
			Buttons = if amount > 0
				then { { Text = `{Ui.number(price)} Gems`, Enabled = gems >= price, OnClick = buy(resource) } }
				else nil,
		})
	end

	local shieldLeft = save.ShieldUntil - workspace:GetServerTimeNow()
	local isBeginner = RaidConfig.IsBeginner(save.Raids)
	local shield = GemShop.SHIELD
	table.insert(rows, {
		Picture = { Icon = "🛡️" },
		Text = if isBeginner
			then `You don't need a shield yet.\nNobody can raid you until you've finished {RaidConfig.BEGINNER_RAIDS} raids.`
			elseif shieldLeft > 0 then `Shield: nobody can raid you for {Ui.time(shieldLeft)}`
			else `Shield for {Ui.time(shield.Seconds)}\nNobody can raid you. Ends when you raid someone.`,
		Buttons = if isBeginner or shieldLeft > 0
			then nil
			else { { Text = `{shield.Price} Gems`, Enabled = gems >= shield.Price, OnClick = buy("Shield") } },
	})

	for _, product in GemShop.PRODUCTS do
		if product.Id == 0 then
			continue
		end
		local price = self._prices[product.Id]
		table.insert(rows, {
			Picture = { Icon = "💎" },
			Text = `{Ui.number(product.Gems)} Gems`,
			Buttons = {
				{
					Text = if price then `{Ui.number(price)} Robux` else "Buy",
					OnClick = function()
						MarketplaceService:PromptProductPurchase(Players.LocalPlayer, product.Id)
					end,
				},
			},
		})
	end
	return rows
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
	Ui.menuButton(6, "💎", "Gems", function()
		self:_loadPrices()
		window.Toggle()
	end)
end

return GemShopVisualize.new()
