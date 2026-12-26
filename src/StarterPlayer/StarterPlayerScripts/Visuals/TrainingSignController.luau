--!strict
-- ป้ายเหนือ Summon Altar กับ Spell Forge: กำลังฝึกใคร เหลือกี่ตัว อีกนานแค่ไหน
-- ว่างอยู่ทั้งที่ยังมีที่ = รูปธนูหรือขวดยาชวนไปฝึก, เต็มแล้ว = ไม่มีป้าย; แตะป้าย = เปิดหน้าฝึก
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

type Sign = {
	Gui: BillboardGui,
	Button: TextButton,
	Icon: TextLabel,
	Work: Frame, -- รูปของตัวที่ฝึกอยู่ จำนวน และแถบเวลา
	Photo: Ui.Photo,
	Count: TextLabel,
	Meter: Ui.Meter,
}

local TrainingSignController = {}
TrainingSignController.__index = TrainingSignController
function TrainingSignController.new()
	local self = setmetatable({}, TrainingSignController)
	self._PlayerDataController = nil
	self._BuildingStore = nil
	self._BuildingVisualize = nil
	self._BattleController = nil
	return self
end

function TrainingSignController:SetDependencies(locator)
	self._PlayerDataController = locator:Get("PlayerDataController")
	self._BuildingStore = locator:Get("BuildingStore")
	self._BuildingVisualize = locator:Get("BuildingVisualize")
	self._BattleController = locator:Get("BattleController")
end

local function createSign(buildingType: string): Sign
	-- อยู่ใน PlayerGui ถึงจะกดได้
	local canvas = Ui.billboard(Players.LocalPlayer:WaitForChild("PlayerGui"), `{buildingType}Sign`, nil, BUSY)
	local button, face = Ui.button(canvas, Ui.COLORS.Beige, 12, {
		Name = `{buildingType}Sign`,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
	})
	button.Activated:Connect(function()
		EventBus:Emit(Events.LOCAL_TOGGLE_UI, "Train")
	end)
	local work = Ui.new("Frame", face, { Name = "Work", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	local photo = Ui.photo(work, { Position = UDim2.fromOffset(4, 4), Size = UDim2.fromOffset(34, 34) })
	return {
		Gui = canvas.Parent :: BillboardGui,
		Button = button,
		Icon = Ui.icon(face, if buildingType == "SpellForge" then "Spells" else "Train", 32, {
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
function TrainingSignController:_point(buildings: BaseStats.Buildings, buildingType: string): Instance?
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

function TrainingSignController:_draw(sign: Sign, buildingType: string)
	local save: any = self._PlayerDataController:GetAll()
	local isHome = save and not self._BattleController:IsAway()
	local point: Instance? = if isHome then self:_point(save.PlayerBuildings, buildingType) else nil
	local isForge, now = buildingType == "SpellForge", workspace:GetServerTimeNow()
	local current: Army.Troop?, count = nil, 0
	for _, troop: Army.Troop in if point then save.Troops else {} do -- เรียงตามคิวอยู่แล้ว
		if troop.DoneAt > now and (UnitConfig.SpellOf(troop.UnitEnum) ~= nil) == isForge then
			current = current or troop
			count += 1
		end
	end
	local hasRoom = false
	if point then
		local used, buildings = Army.Space(save.Troops), save.PlayerBuildings
		hasRoom = if isForge
			then used.Spells < Army.SpellSpace(buildings)
			else used.Camp < BaseStats.ArmySpace(buildings)
	end

	if point then
		sign.Gui.Adornee = point :: any
	end
	sign.Gui.Enabled = point ~= nil and (current ~= nil or hasRoom)
	sign.Icon.Visible, sign.Work.Visible = current == nil, current ~= nil
	local size = if current then BUSY else IDLE
	sign.Button.Size = UDim2.fromOffset(size.X, size.Y - 2)
	if current then
		local unitEnum, left = current.UnitEnum, current.DoneAt - now
		local level = UnitPage.LevelOf(save, unitEnum)
		local data = UnitConfig:GetUnitLevelDataByEnum(unitEnum, level) :: any
		Ui.setPhoto(sign.Photo, Ui.picture("Units", GameEnum:GetUnitTypeById(unitEnum), level))
		sign.Count.Text = `x{count}`
		Ui.setMeter(sign.Meter, 1 - left / data.TrainTime, Ui.time(left), Ui.COLORS.Green)
	end
end

function TrainingSignController:Start()
	for _, buildingType in { "SummonAltar", "SpellForge" } do
		local sign = createSign(buildingType)
		sign.Gui.Enabled = false -- จนกว่าเซฟจะมา
		Ui.onRefresh(function()
			self:_draw(sign, buildingType)
		end)
	end
end

return TrainingSignController.new()
