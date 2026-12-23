--!strict
-- แถบเวลาบนตึกที่กำลังสร้างหรืออัปเกรด
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Ui = require(ReplicatedStorage.Utils.Ui)

local CONFIG = {
	STATUS_POINT = "Attachment",
}

export type ProgresiveData = {
	StartTime: number,
	EndTime: number,

	StatusBar: BillboardGui,
	FillBar: Frame,
	Counter: TextLabel,
}

local BuilderHutController = {}
BuilderHutController.__index = BuilderHutController
function BuilderHutController.new()
	local self = setmetatable({}, BuilderHutController)
	self._BuilderStatusTemplate = nil
	self._BuilderStatusStore = {} :: { [Model]: ProgresiveData }
	return self
end

function BuilderHutController:RegisterBuildingProgressBar(model: Model, endTime: number, startTime: number)
	local statusGui = self._BuilderStatusTemplate:Clone()
	statusGui.Parent = model:FindFirstChild(CONFIG.STATUS_POINT, true) or model.PrimaryPart

	local MainFrame = statusGui:FindFirstChild("MainFrame") :: Frame
	local ProgressiveBar = MainFrame:FindFirstChild("ProgressiveBar") :: Frame
	local TimeCountDown = MainFrame:FindFirstChild("TimeCountDown") :: TextLabel

	self._BuilderStatusStore[model] = {
		StartTime = startTime,
		EndTime = endTime,
		StatusBar = statusGui,
		FillBar = ProgressiveBar:FindFirstChild("Fill", true) :: Frame,
		Counter = TimeCountDown:FindFirstChild("Counter", true) :: TextLabel,
	}
	self:UpdateBuildingProgressBar(model)
end

function BuilderHutController:UpdateBuildingProgressBar(model: Model)
	local data = self._BuilderStatusStore[model]
	local left = math.max(0, data.EndTime - workspace:GetServerTimeNow())
	local total = math.max(1, data.EndTime - data.StartTime)
	data.FillBar.Size = UDim2.fromScale(math.clamp(1 - left / total, 0, 1), 1)
	data.Counter.Text = Ui.time(left)
end

function BuilderHutController:BuildingComplated(model: Model)
	local data = self._BuilderStatusStore[model]
	if data then
		data.StatusBar:Destroy()
		self._BuilderStatusStore[model] = nil
	end
end

function BuilderHutController:Init()
	self._BuilderStatusTemplate =
		ReplicatedStorage:WaitForChild("Assets"):WaitForChild("UI"):WaitForChild("BuilderStatus")
end

function BuilderHutController:Start()
	task.spawn(function()
		while true do
			task.wait(1)
			for model in self._BuilderStatusStore do
				self:UpdateBuildingProgressBar(model)
			end
		end
	end)
end

return BuilderHutController.new()
