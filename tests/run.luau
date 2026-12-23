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

local files = {}
for _, name in fs.readDir("tests") do
	if name:match("%.test%.luau$") then
		table.insert(files, "tests/" .. name)
	end
end
table.sort(files)

local results: { [string]: any } = {}
local running = #files
for _, file in files do
	task.spawn(function()
		results[file] = process.exec("lune", { "run", file })
		running -= 1
	end)
end
while running > 0 do
	task.wait(0.05)
end

local failedFiles = 0
for _, file in files do
	local result = results[file]
	stdio.write(`\n══════ {file} ══════\n{result.stdout}`)
	stdio.ewrite(result.stderr)
	if not result.ok then
		failedFiles += 1
	end
end

stdio.write(`\n════════════════════════════\n`)
stdio.write(`รวม {#files} ไฟล์, ล้มเหลว {failedFiles} ไฟล์\n`)
process.exit(if failedFiles > 0 then 1 else 0)
