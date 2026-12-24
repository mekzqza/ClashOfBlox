--!strict
--[[
	ชุดทดสอบจิ๋วสำหรับรันด้วย Lune (ไม่ต้องเปิด Roblox Studio)
	-----------------------------------------------------------
	ลงทะเบียนเทสด้วย testkit.test(name, fn) แล้วปิดท้ายไฟล์ด้วย:
		process.exit(testkit.run())
	เพื่อให้ exit code = จำนวนเทสที่ล้มเหลว (0 = ผ่านหมด)
]]

local process = require("@lune/process")

local testkit = {}

type Case = { name: string, fn: () -> () }
local cases: { Case } = {}

function testkit.test(name: string, fn: () -> ())
	table.insert(cases, { name = name, fn = fn })
end

-- ── assertions ───────────────────────────────────────────────────
function testkit.eq(actual: any, expected: any, msg: string?)
	-- == ของตารางเทียบว่าเป็นตารางใบเดียวกันไหม ไม่ได้เทียบของข้างใน: เทียบเป็นข้อความหรือจำนวนแทน
	assert(type(expected) ~= "table", "eq ใช้กับตารางไม่ได้")
	if actual ~= expected then
		error(
			`{msg or "ค่าไม่ตรงกัน"} (expected '{tostring(expected)}', got '{tostring(actual)}')`,
			2
		)
	end
end

function testkit.ok(value: any, msg: string?)
	if not value then
		error(msg or "คาดหวังค่าที่เป็น truthy", 2)
	end
end

function testkit.isNil(value: any, msg: string?)
	if value ~= nil then
		error(`{msg or "คาดหวัง nil"}, got '{tostring(value)}'`, 2)
	end
end

function testkit.notNil(value: any, msg: string?)
	if value == nil then
		error(msg or "คาดหวังค่าที่ไม่ใช่ nil", 2)
	end
end

function testkit.throws(fn: () -> (), msg: string?)
	local ok = pcall(fn)
	if ok then
		error(msg or "คาดหวังให้ฟังก์ชัน error แต่ไม่ error", 2)
	end
end

-- PlayerDataService ปลอมสำหรับ unit test: ข้อมูลอยู่ใน data ตรงๆ แก้และตรวจได้เลย
function testkit.dataService(data: any): any
	local service = {}
	local function find(key: string): (any, string)
		local target, keys = data, key:split(".")
		for index = 1, #keys - 1 do
			target = target[keys[index]]
		end
		return target, keys[#keys]
	end
	function service.GetAll()
		return data
	end
	function service.Get(_, _, key: string): any
		local target, last = find(key)
		return target[last]
	end
	function service.Set(_, _, key: string, value: any): boolean
		local target, last = find(key)
		target[last] = value
		return true
	end
	function service.Increment(self: any, player: any, key: string, amount: number): boolean
		return self:Set(player, key, self:Get(player, key) + amount)
	end
	function service.Spend(self: any, player: any, key: string, amount: number): boolean
		return self:Get(player, key) >= amount and self:Increment(player, key, -amount)
	end
	return service
end

-- ── runner ───────────────────────────────────────────────────────
-- คืนจำนวนเทสที่ล้มเหลว (ใช้เป็น exit code ได้เลย)
-- ตั้ง TEST_PART=1/3 = รันเฉพาะเทสที่ 1, 4, 7, ... ไฟล์ที่ช้าจึงแบ่งไปทำพร้อมกันหลาย process ได้ (ดู run.luau)
function testkit.run(): number
	local part, parts = string.match(process.env.TEST_PART or "1/1", "(%d+)/(%d+)")
	local passed, failed = 0, 0
	print(`\n── running {#cases} test(s), part {part}/{parts} ──`)
	for index, case in cases do
		if (index - tonumber(part) :: number) % tonumber(parts) :: number ~= 0 then
			continue
		end
		local ok, err = pcall(case.fn)
		if ok then
			passed += 1
			print(`  ✓ {case.name}`)
		else
			failed += 1
			print(`  ✗ {case.name}`)
			print(`      {tostring(err)}`)
		end
	end
	print(`\n{passed} passed, {failed} failed\n`)
	return failed
end

return testkit
