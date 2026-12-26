--!strict
-- ไอเทมและสกิลของผู้เล่น: ใส่ สุ่ม อัปเกรด และของที่ได้จากการ raid
-- (กติกาอยู่ใน ItemConfig, SkillConfig และ Kit ซึ่งหน้าจอใช้ชุดเดียวกัน)
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)

local Army = require(ReplicatedStorage.Shared.Army)
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local RaidConfig = require(ReplicatedStorage.Shared.RaidConfig)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local guard = IdempotentGuard.new("KitService")

local COMMANDER = GameEnum:GetUnitTypeIdByName("Commander")

local KitService = {}
KitService.__index = KitService
function KitService.new()
	local self = setmetatable({}, KitService)
	self._PlayerDataService = nil
	return self
end

function KitService:_refuse(player: Player, reason: string)
	EventBus:Emit(Events.S2C_NOTICE, { Player = player, Text = reason })
end

function KitService:_items(player: Player): ItemConfig.Owned
	return self._PlayerDataService:Get(player, "Items") or {}
end

function KitService:_skills(player: Player): SkillConfig.Owned
	return self._PlayerDataService:Get(player, "Skills") or {}
end

-- ── ไอเทม ────────────────────────────────────────────────────────

function KitService:_putItem(player: Player, name: string, level: number, on: string?)
	self._PlayerDataService:Set(player, `Items.{name}`, { Level = level, On = on })
end

-- unitEnum = 0: ถอดเก็บ; ของที่อยู่ช่องนั้นก่อนหน้าถูกถอดให้เอง
function KitService:Wear(player: Player, name: string, unitEnum: number)
	local owned: ItemConfig.Owned = self:_items(player)
	local unitType = GameEnum:GetUnitTypeById(unitEnum)
	local slot = ItemConfig.SlotOf(unitType, name)
	if not owned[name] or (unitEnum ~= 0 and not slot) then
		return
	end
	local before: string? = if slot then ItemConfig.WornBy(owned, unitType)[slot] else nil
	if before and before ~= name then
		self:_putItem(player, before, owned[before].Level, nil :: string?)
	end
	self:_putItem(player, name, owned[name].Level, if slot then unitType else nil)
end

-- ของจาก raid ที่จบแล้ว
function KitService:Reward(player: Player, reward: RaidConfig.Reward)
	if reward.Orbs > 0 then
		self._PlayerDataService:Increment(player, "Orbs", reward.Orbs)
	end
	local name = reward.Item
	if name then
		local owned: ItemConfig.Owned = self:_items(player)
		local before = owned[name]
		local level = if before then math.min(before.Level + 1, ItemConfig.MAX_LEVEL) else 1
		self:_putItem(player, name, level, if before then before.On else nil)
	end
end

-- ── สกิล ─────────────────────────────────────────────────────────

function KitService:_putSkill(player: Player, name: string, level: number, isOn: boolean?)
	self._PlayerDataService:Set(player, `Skills.{name}`, { Level = level, IsOn = isOn or nil })
end

-- ค่ายฮีโร่สูงพอให้ฮีโร่ตัวนี้ (หรือสกิลของมัน) อยู่ที่ level นี้หรือยัง; ยัง = บอกผู้เล่น
function KitService:_isUnlocked(player: Player, unitEnum: number, level: number): boolean
	local buildings = self._PlayerDataService:Get(player, "PlayerBuildings") or {}
	local buildingType, needed = Army.Needs(unitEnum, level)
	if needed > BaseStats.LevelOf(buildings, buildingType) then
		self:_refuse(player, `You need a level {needed} {GameEnum.Display(buildingType)} first`)
		return false
	end
	return true
end

function KitService:_freeSlots(player: Player): number
	local level = Army.LevelOf(self._PlayerDataService:Get(player, "TroopLevels") or {}, COMMANDER, os.time())
	return SkillConfig.Slots(level) - SkillConfig.CountOn(self:_skills(player))
end

-- สุ่มได้เมื่อมี Skill Shrine; ได้สกิลเดิม = สกิลนั้นขึ้น level ฟรี; มีที่ว่างก็พกให้เลย
function KitService:Roll(player: Player)
	local buildings = self._PlayerDataService:Get(player, "PlayerBuildings") or {}
	local rareChance = BaseStats.Sum(buildings, "SkillShrine", "RareChance")
	if rareChance == 0 then
		self:_refuse(player, "Build a Skill Shrine first")
		return
	end
	local owned = self:_skills(player)
	local name = SkillConfig.Roll(owned, rareChance, math.random())
	if not name then
		self:_refuse(player, "You have every skill at the highest level")
		return
	elseif not self._PlayerDataService:Spend(player, "Orbs", SkillConfig.ROLL_PRICE) then
		return
	end
	local before = owned[name]
	local level = if before then before.Level + 1 else 1
	self:_putSkill(player, name, level, if before then before.IsOn else self:_freeSlots(player) > 0)
	EventBus:Emit(Events.S2C_SKILL_ROLLED, { Player = player, Skill = name, Level = level })
end

function KitService:Upgrade(player: Player, name: string)
	local owned = self:_skills(player)
	local level = SkillConfig.LevelOf(owned, name) + 1
	local data = SkillConfig.LevelData(name, level)
	if level == 1 then
		return -- ยังไม่มีสกิลนี้
	elseif not data then
		self:_refuse(player, "That's the limit")
		return
	end
	local caster = GameEnum:GetUnitTypeIdByName(SkillConfig.CasterOf(name) :: string)
	if
		self:_isUnlocked(player, caster, level)
		and self._PlayerDataService:Spend(player, Army.RESOURCE, data.UpgradeCost)
	then
		self:_putSkill(player, name, level, owned[name] and owned[name].IsOn)
	end
end

-- พกอยู่ = เอาออก, ไม่ได้พก = พกไป
function KitService:Carry(player: Player, name: string)
	local skill = self:_skills(player)[name]
	if not skill or SkillConfig.CasterOf(name) ~= "Commander" then
		return -- สกิลของฮีโร่ติดตัวมันเสมอ
	elseif not skill.IsOn and self:_freeSlots(player) <= 0 then
		self:_refuse(player, "Unequip another skill first")
		return
	end
	self:_putSkill(player, name, skill.Level, not skill.IsOn)
end

function KitService:Init()
	if not guard:MarkInitialized() then
		return
	end
	self._PlayerDataService = ServiceLocator:Get("PlayerDataService")
end

function KitService:Start()
	if not guard:MarkStarted() then
		return
	end

	EventBus:On(Events.C2S_WEAR_ITEM, function(data)
		if self._PlayerDataService:IsDataLoaded(data.Player) then
			self:Wear(data.Player, data.Item, data.UnitEnum)
		end
	end)

	EventBus:On(Events.C2S_SKILL_ACTION, function(data)
		if not self._PlayerDataService:IsDataLoaded(data.Player) then
			return
		elseif data.Action == "Roll" then
			self:Roll(data.Player)
		elseif data.Action == "Upgrade" then
			self:Upgrade(data.Player, data.Skill)
		elseif data.Action == "Carry" then
			self:Carry(data.Player, data.Skill)
		end
	end)
end

return KitService
