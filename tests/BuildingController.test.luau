--!strict
--[[
	ฐานของเราต้องหายไปทั้งฐานตอน raid และกลับมาครบ รวมตึกที่สร้างเสร็จระหว่างนั้น
		lune run tests/BuildingController.test.luau
]]

local process = require("@lune/process")
local roblox = require("@lune/roblox")
local testkit = require("./testkit")
local Harness = require("./harness")

local MINE = 10
local function noop() end

local function setup(): any
	local h: any = Harness.new()
	h:mock("ReplicatedStorage.SystemsShared.EventBus", { Emit = noop })
	local makeEnv = h._makeEnv
	h._makeEnv = function(self: any, node: any)
		local env = makeEnv(self, node)
		env.Instance = roblox.Instance
		env.Color3 = roblox.Color3
		env.warn = noop
		return env
	end

	local controller = h:require("StarterPlayer.StarterPlayerScripts.Gameplay.BuildingController")
	controller._BuildingFolder = roblox.Instance.new("Folder")
	controller._PlayerFolder = roblox.Instance.new("Folder")
	controller._BuildingStore = h:require("StarterPlayer.StarterPlayerScripts.Core.BuildingStore")
	controller._GridController = { GridCoordsToWorld = noop }
	controller._BuilderHutController = { BuildingComplated = noop }
	controller._ResourceController = { RegisterColector = noop }
	controller._MainDisplayController = { UpdateBuilderHutSlots = noop }
	controller._PlayerDataController = {
		GetAll = function()
			return { BuilderHutSlot = 2 }
		end,
	}
	controller._createBuilding = function()
		return roblox.Instance.new("Model")
	end
	controller._createFootPrints = function()
		return roblox.Instance.new("Part")
	end
	controller:ShowAllBuilding()
	return controller
end

testkit.test(
	"ตึกที่เสร็จระหว่าง raid ถูกซ่อนไปด้วย",
	function()
		local controller = setup()
		local store = controller._BuildingStore
		local function finish(id: string)
			store:AddBuilding(id, 0, 0, MINE, 0, 0, 0, nil)
			controller:BuildingComplete(id)
		end
		local function visible(id: string): boolean
			return store:GetBuildingData(id).BuildingModel:IsDescendantOf(controller._PlayerFolder)
		end

		finish("n1")
		testkit.ok(visible("n1"))

		controller:HideAllBuilding()
		finish("n2")
		testkit.ok(
			not visible("n1") and not visible("n2"),
			"โผล่กลางฐานคู่ต่อสู้"
		)

		controller:ShowAllBuilding()
		testkit.ok(visible("n1") and visible("n2"))
	end
)

process.exit(testkit.run())
