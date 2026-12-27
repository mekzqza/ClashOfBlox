--!strict
-- ป้ายเหนือตึกที่ทำงานได้: กำลังทำอะไร เหลือเท่าไหร่ อีกนานแค่ไหน
-- ว่างอยู่และมีอะไรให้ทำ = ไอคอนชวนให้กด, ไม่มีอะไรให้ทำ = ไม่มีป้าย; แตะป้าย = เปิดหน้าต่างของตึก
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local Events = require(ReplicatedStorage.Shared.Events)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local Ui = require(ReplicatedStorage.Utils.Ui)
local UnitPage = require(ReplicatedStorage.Utils.UnitPage)

local FIELD = BaseStats.FIELD
local BUSY, IDLE = Vector2.new(126, 46), Vector2.new(50, 46)

type Work = { UnitEnum: number, Count: number?, DoneAt: number, Seconds: number }
-- Look = งานที่ตึกทำอยู่ (nil = ว่าง) และมีอะไรให้ทำไหม
type Kind = { Icon: string, Opens: string, Look: (save: any, now: number) -> (Work?, boolean) }

type Sign = {
	Gui: BillboardGui,
	Button: TextButton,
	Icon: TextLabel,
	Work: Frame, -- รูปของตัวที่ทำอยู่ จำนวน และแถบเวลา
	Photo: Ui.Photo,
	Count: TextLabel,
	Meter: Ui.Meter,
}

local function training(isForge: boolean): (save: any, now: number) -> (Work?, boolean)
	return function(save, now)
		local work: Work?, count = nil, 0
		for _, troop: Army.Troop in save.Troops do -- เรียงตามคิวอยู่แล้ว
			if troop.DoneAt <= now or (UnitConfig.SpellOf(troop.UnitEnum) ~= nil) ~= isForge then
				continue
			end
			count += 1
			if not work then
				local level = UnitPage.LevelOf(save, troop.UnitEnum)
				local data = UnitConfig:GetUnitLevelDataByEnum(troop.UnitEnum, level) :: any
				work = { UnitEnum = troop.UnitEnum, DoneAt = troop.DoneAt, Seconds = data.TrainTime }
			end
		end
		if work then
			work.Count = count
		end
		local used, buildings = Army.Space(save.Troops), save.PlayerBuildings
		return work,
			if isForge then used.Spells < Army.SpellSpace(buildings) else used.Camp < BaseStats.ArmySpace(buildings)
	end
end

-- อัปเกรดใครอยู่ หรือมีเงินพอให้อัปเกรดใครไหม
local function research(save: any, now: number): (Work?, boolean)
	local canStart = false
	for _, unitEnum in UnitConfig.ALL do
		local level = UnitPage.LevelOf(save, unitEnum) + 1
		local data = Army.LevelData(unitEnum, level, save.PlayerBuildings)
		if data and not UnitConfig.IsHero(unitEnum) then
			local doneAt = Army.UpgradeDoneAt(save.TroopLevels, unitEnum, now)
			if doneAt ~= 0 then
				return { UnitEnum = unitEnum, DoneAt = doneAt, Seconds = data.UpgradeTime }, true
			end
			canStart = canStart
				or (save[Army.RESOURCE] >= data.UpgradeCost and not UnitPage.Missing(save, unitEnum, level))
		end
	end
	return nil, canStart
end

local SIGNS: { [string]: Kind } = {
	RuneLab = { Icon = "Research", Opens = "Research", Look = research },
	SummonAltar = { Icon = "Train", Opens = "Train", Look = training(false) },
	SpellForge = { Icon = "Spells", Opens = "Train", Look = training(true) },
	SkillShrine = {
		Icon = "Skills",
		Opens = "Skills",
		Look = function(save)
			return nil, UnitPage.CanRoll(save)
		end,
	},
}

local BuildingSignController = {}
BuildingSignController.__index = BuildingSignController
function BuildingSignController.new()
	local self = setmetatable({}, BuildingSignController)
	self._PlayerDataController = nil
	self._BuildingStore = nil
	self._BuildingVisualize = nil
	self._BattleController = nil
	return self
end

function BuildingSignController:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._BuildingStore = locator:Get("BuildingStore")
	self._BuildingVisualize = locator:Get("BuildingVisualize")
	self._BattleController = locator:Get("BattleController")
end

local function createSign(buildingType: string, kind: Kind): Sign
	-- อยู่ใน PlayerGui ถึงจะกดได้
	local canvas = Ui.billboard(Players.LocalPlayer:WaitForChild("PlayerGui"), `{buildingType}Sign`, nil, BUSY, true)
	local button, face = Ui.button(canvas, Ui.COLORS.Beige, 12, {
		Name = `{buildingType}Sign`,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
	})
	button.Activated:Connect(function()
		EventBus:Emit(Events.LOCAL_TOGGLE_UI, kind.Opens)
	end)
	local work = Ui.new("Frame", face, { Name = "Work", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	local photo = Ui.photo(work, { Position = UDim2.fromOffset(4, 4), Size = UDim2.fromOffset(34, 34) })
	return {
		Gui = canvas.Parent :: BillboardGui,
		Button = button,
		Icon = Ui.icon(face, kind.Icon, 32, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
		}),
		Work = work,
		Photo = photo,
		Count = Ui.label(photo.Frame, {
			Name = "Count",
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, 0, 1, 3),
			Size = UDim2.fromOffset(34, 16),
			TextSize = 15,
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 3,
		}, 1.5),
		Meter = Ui.meter(work, { Position = UDim2.fromOffset(42, 11), Size = UDim2.new(1, -47, 0, 20) }),
	}
end

-- จุดแขวนป้ายของตึกชนิดนี้; nil = ยังไม่มี สร้างยังไม่เสร็จ หรือเลือกตึกนี้อยู่ (ป้ายชื่ออยู่ตรงนั้นแทน)
function BuildingSignController:_point(buildings: BaseStats.Buildings, buildingType: string): Instance?
	local buildingEnum = GameEnum:GetBuildingTypeIdByName(buildingType)
	for buildingId, record in buildings do
		if record[FIELD.BuildingEnum] == buildingEnum and record[FIELD.BuildingLevel] > 0 then
			local building = self._BuildingStore:GetBuildingData(buildingId)
			local model: Model? = building and building.BuildingModel
			if model and not self._BuildingVisualize:IsShown(buildingId) then
				return model:FindFirstChild("Attachment", true) or model.PrimaryPart
			end
		end
	end
	return nil
end

function BuildingSignController:_draw(sign: Sign, buildingType: string, kind: Kind)
	local save: any = self._PlayerDataController:GetAll()
	local isHome = save and not self._BattleController:IsAway()
	local point: Instance? = if isHome then self:_point(save.PlayerBuildings, buildingType) else nil
	if not point then
		sign.Gui.Enabled = false
		return
	end
	local now = workspace:GetServerTimeNow()
	local work, hasMore = kind.Look(save, now)
	sign.Gui.Adornee = point :: any
	sign.Gui.Enabled = work ~= nil or hasMore
	sign.Icon.Visible, sign.Work.Visible = work == nil, work ~= nil
	local size = if work then BUSY else IDLE
	sign.Button.Size = UDim2.fromOffset(size.X, size.Y - 2)
	if work then
		local unitType, left = GameEnum:GetUnitTypeById(work.UnitEnum), work.DoneAt - now
		Ui.setPhoto(sign.Photo, Ui.picture("Units", unitType, UnitPage.LevelOf(save, work.UnitEnum)))
		sign.Count.Text = if work.Count then `x{work.Count}` else ""
		Ui.setMeter(sign.Meter, 1 - left / work.Seconds, Ui.time(left), Ui.COLORS.Green)
	end
end

function BuildingSignController:Start()
	for buildingType, kind in SIGNS do
		local sign = createSign(buildingType, kind)
		sign.Gui.Enabled = false -- จนกว่าเซฟจะมา
		Ui.onRefresh(function()
			self:_draw(sign, buildingType, kind)
		end)
	end
end

return BuildingSignController.new()
