--!strict
--[[
    จุดเริ่มของ server: สร้างทุก service แล้วบูตทีละชั้น
    ชั้นบนพร้อมก่อนชั้นล่างเสมอ, service ในชั้นเดียวกันเริ่มพร้อมกัน
    เพิ่ม service ใหม่ = เพิ่มบรรทัดเดียวใน LAYERS
]]
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Promise = require(ReplicatedStorage.Packages.Promise)
local ServiceLocator = require(ServerScriptService.Utils.ServiceLocator)
local Services: any = ServerScriptService:WaitForChild("Services")

local LAYERS: { { Name: string, Services: { ModuleScript } } } = {
	{ Name = "Core", Services = { Services.Core.CmdrService, Services.Core.ServerNetWorkHandler } },
	{ Name = "Data", Services = { Services.Data.PlayerDataService, Services.Data.FirstLoadService } },
	{
		Name = "GamePlay",
		Services = {
			Services.GamePlay.Match.BattleService,
			Services.GamePlay.Match.RaidService,
			Services.GamePlay.Match.TroopService,
			Services.GamePlay.Match.KitService,
			Services.GamePlay.Match.TrophyService,
			Services.GamePlay.Defrens.GridService,
			Services.GamePlay.Defrens.BuildingService,
			Services.GamePlay.Clan.ClanService,
			Services.GamePlay.Clan.WarService,
		},
	},
	{
		Name = "Economy",
		Services = {
			Services.GamePlay.Economy.ResourceService,
			Services.GamePlay.Economy.ExperienceService,
			Services.GamePlay.Economy.GemService,
			Services.GamePlay.Economy.DailyService,
		},
	},
}

local TIMEOUT = 15 -- วินาทีต่อ service ต่อขั้น

for _, layer in LAYERS do
	for _, module in layer.Services do
		local loaded: any = (require :: any)(module)
		ServiceLocator:Register(module.Name, if loaded.new then loaded.new() else loaded)
	end
end

local function run(name: string, phase: "Init" | "Start"): any
	return Promise.try(function()
		local service: any = ServiceLocator:Get(name)
		service[phase](service)
	end)
		:timeout(TIMEOUT)
		:catch(function(err)
			error(`[Server] ❌ {name} {phase} failed: {err}`)
		end)
end

-- ทุก service Init ครบก่อน ถึงจะเริ่ม Start (ใน Start จึงเรียกหากันได้)
local boot = Promise.resolve()
for _, phase: "Init" | "Start" in { "Init", "Start" } :: { any } do
	for _, layer in LAYERS do
		boot = boot:andThen(function()
			local running = {}
			for _, module in layer.Services do
				table.insert(running, run(module.Name, phase))
			end
			return Promise.all(running)
		end)
	end
end
boot:andThen(function()
	print("[Server] ✅ all services started")
end)
