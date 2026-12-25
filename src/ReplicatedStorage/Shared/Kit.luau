--!strict
--[[
    สิ่งที่ทหารหนึ่งชนิดพกไปรบ: โบนัสจากไอเทมที่ใส่ และสกิลที่กดใช้ได้
    server คิดจากเซฟครั้งเดียวตอนเริ่ม raid แล้วทุกเครื่องใช้ชุดเดียวกัน ใส่ของใหม่ระหว่างรบจึงไม่มีผล
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameEnum = require(ReplicatedStorage.Shared.GameEnum)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local SkillConfig = require(ReplicatedStorage.Shared.SkillConfig)
local UnitConfig = require(ReplicatedStorage.Shared.UnitConfig)

export type Skill = { Name: string, Level: number }
export type Kit = { Bonus: ItemConfig.Bonus, Skills: { Skill } }
export type Kits = { [string]: Kit } -- key = ชื่อทหาร; ไม่มีในนี้ = ไม่ได้พกอะไร

local Kit = {}

-- save = เซฟทั้งก้อน หรือแค่ { Items, Skills }; เซฟเก่าอาจไม่มีสองช่องนี้
function Kit.Of(save: any, unitType: string): Kit
	local bonus: any = {}
	for _, name in ItemConfig.WornBy(save.Items or {}, unitType) do
		for stat, percent in ItemConfig.BonusOf(name, save.Items[name].Level) :: any do
			bonus[stat] = (bonus[stat] or 0) + percent
		end
	end

	local skills: { Skill } = {}
	local owned: SkillConfig.Owned = save.Skills or {}
	local unitData: any = UnitConfig:GetUnitData(unitType)
	for _, name in SkillConfig.ALL do
		local skill: any = SkillConfig.Get(name)
		local isCarried = unitData.IsPlayer and owned[name] and owned[name].IsOn
		if skill.Hero == unitType or isCarried then
			table.insert(skills, { Name = name, Level = SkillConfig.LevelOf(owned, name) })
		end
	end
	return { Bonus = bonus, Skills = skills }
end

function Kit.All(save: any): Kits
	local kits: Kits = {}
	for _, unitEnum in UnitConfig.ALL do
		local unitType = GameEnum:GetUnitTypeById(unitEnum)
		local kit = Kit.Of(save, unitType)
		if next(kit.Bonus) or #kit.Skills > 0 then
			kits[unitType] = kit
		end
	end
	return kits
end

return Kit
