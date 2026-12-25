--!strict
-- แถวของสิ่งที่อัปเกรดได้ (ตึก ทหาร): level ถัดไปได้อะไรเพิ่ม ปุ่มอัปเกรด หรือปุ่มจ่าย Gems ให้เสร็จทันที
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local Ui = require(ReplicatedStorage.Utils.Ui)

local STATS = {
	{ Key = "MaxHp", Name = "HP" },
	{ Key = "Damage", Name = "damage" },
	{ Key = "Push", Name = "cells back" },
	{ Key = "Heal", Name = "healing per second" },
	{ Key = "Boost", Name = "% stronger" },
	{ Key = "ProductionRate", Name = "per second" },
	{ Key = "Capacity", Name = "storage" },
	{ Key = "ArmySpace", Name = "army space" },
	{ Key = "SpellSpace", Name = "spell space" },
	{ Key = "GiftSpace", Name = "more space for clan troops" },
	{ Key = "Faster", Name = "% faster troop upgrades" },
	{ Key = "TrainCost", Name = "to train" },
	{ Key = "RecoverTime", Name = "seconds of rest" },
}

export type Item = {
	Name: string,
	Picture: Ui.Picture,
	Level: number,
	Now: any, -- ตัวเลขของ level นี้; nil = ยังสร้างไม่เสร็จ
	Next: any, -- ตัวเลขของ level ถัดไป; nil = สูงสุดแล้ว
	DoneAt: number, -- เวลาที่งานซึ่งทำอยู่จะเสร็จ; 0 = ว่าง
	Resource: string,
	Needs: string?, -- เงื่อนไขที่ยังขาด เช่น "Nexus level 3"
	OnUpgrade: () -> (),
	OnFinishNow: () -> (),
}

-- เช่น "400 > 500 HP, 50 > 60 damage"
local function describeChange(now: any, nextLevel: any): string
	local parts = {}
	for _, stat in STATS do
		local before, after = now[stat.Key], nextLevel[stat.Key]
		if after and before ~= after then
			table.insert(parts, `{Ui.number(before or 0)} > {Ui.number(after)} {stat.Name}`)
		end
	end
	return table.concat(parts, ", ")
end

-- save อ่านจำนวนเงินที่มี
return function(item: Item, save: { Get: (any, string) -> any? }): Ui.Row
	if item.DoneAt ~= 0 then
		local left = item.DoneAt - workspace:GetServerTimeNow()
		local price = BaseStats.FinishPrice(left)
		return {
			Picture = item.Picture,
			Text = `{item.Name}: level {item.Level + 1} ready in {Ui.time(left)}`,
			Buttons = {
				{
					Text = `Finish now: {price} Gems`,
					Enabled = (save:Get("Gems") :: any or 0) >= price,
					OnClick = item.OnFinishNow,
				},
			},
		}
	end

	local title = `{item.Name}, level {item.Level}`
	if not item.Next then
		-- มี level เดียว (กระท่อม ของตกแต่ง): ไม่ต้องพูดถึง level
		title = if item.Level == 1 then item.Name else `{title} (highest level)`
		return { Picture = item.Picture, Text = `{title}\n{item.Now and item.Now.Description or ""}` }
	end
	return {
		Picture = item.Picture,
		Text = `{title}\n{describeChange(item.Now, item.Next)}`,
		Buttons = {
			{
				Text = if item.Needs
					then `Needs {item.Needs}`
					else `Upgrade: {Ui.number(item.Next.UpgradeCost)} {item.Resource}` .. (if item.Next.UpgradeTime
							> 0
						then `, {Ui.time(item.Next.UpgradeTime)}`
						else ""),
				Enabled = not item.Needs and (save:Get(item.Resource) :: any or 0) >= item.Next.UpgradeCost,
				OnClick = item.OnUpgrade,
			},
		},
	}
end
