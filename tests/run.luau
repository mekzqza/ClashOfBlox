--!strict
--[[
	รัน unit test ทุกไฟล์ (tests/*.test.luau) นอก Roblox Studio
		lune run tests/run

	แต่ละไฟล์เทสรันแยกเป็น subprocess พร้อมกันทั้งหมด (state สะอาด + รันไฟล์เดียวก็ได้ด้วย
	`lune run tests/<ชื่อ>.test.luau`)
]]

local process = require("@lune/process")
local fs = require("@lune/fs")
local stdio = require("@lune/stdio")
local task = require("@lune/task")

-- harness หาไฟล์จาก sourcemap.json จึงต้องใหม่เสมอ
local sourcemap = process.exec("rojo", { "sourcemap", "default.project.json", "-o", "sourcemap.json" })
if not sourcemap.ok then
	stdio.ewrite(sourcemap.stderr)
	process.exit(1)
end

-- ไฟล์ที่ช้าแบ่งเป็นกี่ process: ไฟล์ที่ช้าที่สุดกำหนดว่าทั้งหมดใช้เวลาเท่าไหร่
local PARTS: { [string]: number } = { Raids = 4, Studio = 3, Monkey = 4, Wars = 2, Clans = 2, Defence = 2, Balance = 5 }

type Run = { File: string, Part: string }
local runs: { Run } = {}
local names = fs.readDir("tests")
table.sort(names)
for _, name in names do
	local test = name:match("^(.+)%.test%.luau$")
	for part = 1, if test then PARTS[test] or 1 else 0 do
		table.insert(runs, { File = `tests/{name}`, Part = `{part}/{PARTS[test] or 1}` })
	end
end

local results: { [Run]: any } = {}
local running = #runs
for _, run in runs do
	task.spawn(function()
		results[run] = process.exec("lune", { "run", run.File }, { env = { TEST_PART = run.Part } })
		running -= 1
	end)
end
while running > 0 do
	task.wait(0.05)
end

local failed = 0
for _, run in runs do
	local result = results[run]
	stdio.write(`\n══════ {run.File} ══════\n{result.stdout}`)
	stdio.ewrite(result.stderr)
	if not result.ok then
		failed += 1
	end
end

stdio.write(`\n════════════════════════════\n`)
stdio.write(`รวม {#runs} process, ล้มเหลว {failed}\n`)
process.exit(if failed > 0 then 1 else 0)
