--!strict
-- แถวของสิ่งที่อัปเกรดได้ (ตึก ทหาร): level ถัดไปได้อะไรเพิ่ม ปุ่มอัปเกรด หรือปุ่มจ่าย Gems ให้เสร็จทันที
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)
local Ui = require(ReplicatedStorage.Utils.Ui)

local STATS: { { Key: string, Name: string, Icon: string?, IsTime: boolean? } } = {
	{ Key = "MaxHp", Name = "HP", Icon = "HP" },
	{ Key = "Damage", Name = "damage", Icon = "Damage" },
	{ Key = "Push", Name = "cells back" },
	{ Key = "Heal", Name = "healing per second", Icon = "Heal" },
	{ Key = "Boost", Name = "% stronger" },
	{ Key = "Count", Name = "called", Icon = "Army" },
	{ Key = "Seconds", Name = "seconds", Icon = "Time" },
	{ Key = "Skills", Name = "skills in a raid", Icon = "Skills" },
	{ Key = "ProductionRate", Name = "per second", Icon = "Income" },
	{ Key = "Capacity", Name = "storage", Icon = "Storage" },
	{ Key = "ArmySpace", Name = "army space", Icon = "Space" },
	{ Key = "SpellSpace", Name = "spell space", Icon = "Spells" },
	{ Key = "GiftSpace", Name = "more space for clan troops", Icon = "Clan" },
	{ Key = "Faster", Name = "% faster troop upgrades" },
	{ Key = "RareChance", Name = "% chance of Rare or better", Icon = "Skills" },
	{ Key = "TrainCost", Name = "to train", Icon = "Aethers" },
	{ Key = "RecoverTime", Name = "of rest", Icon = "Time", IsTime = true },
}

export type Item = {
	Name: string,
	Picture: Ui.Picture,
	Text: string?, -- อธิบายว่าคืออะไร
	Level: number,
	Now: any, -- ตัวเลขของ level นี้; nil = ยังไม่มี: โชว์ตัวเลขของ Next เฉยๆ
	Next: any, -- ตัวเลขของ level ถัดไป; nil = สูงสุดแล้ว
	DoneAt: number, -- เวลาที่งานซึ่งทำอยู่จะเสร็จ; 0 = ว่าง
	Resource: string,
	Needs: string?, -- เงื่อนไขที่ยังขาด เช่น "Nexus level 3"
	OnUpgrade: () -> (),
	OnFinishNow: () -> (),
}

local function show(value: number, isTime: boolean?): string
	if isTime then
		return Ui.time(value)
	end
	return if value % 1 == 0 then Ui.number(value) else string.format("%.1f", value)
end

-- เช่น "400 > 500 HP" กับ "50 > 60 damage"
local function changes(now: any, nextLevel: any): { Ui.Amount }
	local amounts: { Ui.Amount } = {}
	for _, stat in STATS do
		local before, after = (now or {})[stat.Key], nextLevel[stat.Key]
		if after and before ~= after then
			local old = if now then `{show(before or 0, stat.IsTime)} > ` else ""
			table.insert(amounts, { Icon = stat.Icon, Text = `{old}{show(after, stat.IsTime)} {stat.Name}` })
		end
	end
	return amounts
end

return function(item: Item): Ui.Row
	local row: Ui.Row = { Picture = item.Picture, Title = `{item.Name}, level {item.Level}`, Text = item.Text }
	if item.DoneAt ~= 0 then
		local left = item.DoneAt - workspace:GetServerTimeNow()
		local total = math.max(if item.Next then item.Next.UpgradeTime else left, 1)
		row.Title = item.Name
		row.Text = nil
		row.Bar = {
			Part = 1 - left / total,
			Text = `Level {item.Level + 1} ready in {Ui.time(left)}`,
			Color = Ui.COLORS.Green,
		}
		row.Buttons = { Ui.buy("Finish now", "Gems", BaseStats.FinishPrice(left), item.OnFinishNow) }
	elseif not item.Next then
		-- มี level เดียว (กระท่อม ของตกแต่ง): ไม่ต้องพูดถึง level
		row.Title = if item.Level == 1 then item.Name else `{item.Name}, level {item.Level} (highest)`
	else
		row.Amounts = changes(item.Now, item.Next)
		local button = Ui.buy("Upgrade", item.Resource, item.Next.UpgradeCost, item.OnUpgrade, item.Next.UpgradeTime)
		if item.Needs then
			button.Amounts = { { Icon = "Lock", Text = item.Needs } }
			button.WhyNot = `You need {item.Needs} first`
		end
		row.Buttons = { button }
	end
	return row
end
