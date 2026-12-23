--!strict
-- เติม level 2 ถึง maxLevel ให้ตารางที่เขียนไว้แค่ level 1: ค่าของ level ก่อนหน้า × ตัวคูณของค่านั้น
-- level ไหนเขียนค่าไว้เอง ใช้ค่าที่เขียน

-- ปัดให้เหลือเลขนำสองหลัก: 938 → 940, 2345 → 2300
-- ไม่ใช้ math.log10: ผลอาจต่างกันในแต่ละเครื่อง แล้ว HP ของ client กับ server จะไม่เท่ากัน
local function roundNicely(value: number): number
	local unit = 1
	while value >= unit * 100 do
		unit *= 10
	end
	return math.round(value / unit) * unit
end

return function(levels: any, growth: { [string]: number }, maxLevel: number)
	for level = 2, maxLevel do
		local data: any = table.clone(levels[level - 1])
		for key, factor in growth do
			if data[key] then
				data[key] = roundNicely(data[key] * factor)
			end
		end
		for key, value in levels[level] or {} do
			data[key] = value
		end
		levels[level] = data
	end
end
