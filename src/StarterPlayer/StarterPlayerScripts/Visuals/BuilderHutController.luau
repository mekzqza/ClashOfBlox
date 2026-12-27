--!strict
-- แถบเวลาบนตึกที่กำลังสร้างหรืออัปเกรด
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Ui = require(ReplicatedStorage.Utils.Ui)

local CONFIG = {
	STATUS_POINT = "Attachment",
	SIZE = Vector2.new(124, 34),
}

type TimeBar = { StartTime: number, EndTime: number, Gui: Instance, Meter: Ui.Meter }

local BuilderHutController = {}
BuilderHutController.__index = BuilderHutController
function BuilderHutController.new()
	local self = setmetatable({}, BuilderHutController)
	self._bars = {} :: { [Model]: TimeBar }
	return self
end

function BuilderHutController:RegisterBuildingProgressBar(model: Model, endTime: number, startTime: number)
	local point: any = model:FindFirstChild(CONFIG.STATUS_POINT, true) or model.PrimaryPart
	local canvas = Ui.billboard(point, "TimeBar", point, CONFIG.SIZE, true)
	-- ใต้ป้ายชื่อที่ขึ้นตอนเลือกตึก
	local gui = canvas.Parent :: BillboardGui
	gui.SizeOffset = Vector2.new(0, -0.5)
	local meter = Ui.meter(canvas, { Position = UDim2.fromOffset(16, 5), Size = UDim2.new(1, -18, 0, 24) })
	Ui.outline(meter.Frame, 2)
	Ui.icon(canvas, "Builders", 34, { ZIndex = 3 })
	self._bars[model] = { StartTime = startTime, EndTime = endTime, Gui = gui, Meter = meter }
	self:UpdateBuildingProgressBar(model)
end

function BuilderHutController:UpdateBuildingProgressBar(model: Model)
	local bar: TimeBar = self._bars[model]
	local left = math.max(0, bar.EndTime - workspace:GetServerTimeNow())
	local total = math.max(1, bar.EndTime - bar.StartTime)
	Ui.setMeter(bar.Meter, 1 - left / total, Ui.time(left), Ui.COLORS.Green)
end

function BuilderHutController:BuildingComplated(model: Model)
	local bar = self._bars[model]
	if bar then
		bar.Gui:Destroy()
		self._bars[model] = nil
	end
end

function BuilderHutController:Start()
	task.spawn(function()
		while true do
			task.wait(1)
			for model in self._bars do
				self:UpdateBuildingProgressBar(model)
			end
		end
	end)
end

return BuilderHutController.new()
