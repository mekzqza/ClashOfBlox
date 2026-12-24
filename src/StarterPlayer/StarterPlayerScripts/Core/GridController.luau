--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)

local CONFIG = {
	CELL_SIZE = 4,
	BASE_DEBUG = "Base1",
	GRID_PART = "LogicPart",
	SEARCH_RADIUS = 50, -- ช่อง ครอบทั้งฐาน
}

local GridController = {}
GridController.__index = GridController
function GridController.new()
	local self = setmetatable({}, GridController)
	self._Structure = nil :: Folder?
	self._GridPart = nil
	self._PlayerFolder = nil :: Folder?
	self._validCells = {} :: { [string]: true }
	-- จำนวนตึกบนช่อง: ตอนย้ายกำแพงทั้งแถว หลังที่มาถึงก่อนยืนซ้อนหลังที่ยังไม่ออกไปครู่หนึ่ง
	self._occupiedCells = {} :: { [string]: number }
	self._gridOriginX = 0 :: number
	self._gridOriginZ = 0 :: number
	self._gridSurfaceY = 0 :: number

	return self
end

function GridController:_gridKeyfromCoords(gridx: number, gridz: number): string
	return `{gridx},{gridz}`
end

function GridController:GridCoordsToWorld(startX: number, startZ: number, sizeX: number, sizeZ: number): Vector3
	local x = self._gridOriginX + startX * CONFIG.CELL_SIZE + sizeX * CONFIG.CELL_SIZE / 2
	local z = self._gridOriginZ + startZ * CONFIG.CELL_SIZE + sizeZ * CONFIG.CELL_SIZE / 2
	return Vector3.new(x, self._gridSurfaceY, z)
end

function GridController:RegisterZone(part: BasePart)
	self._gridOriginX = part.Position.X - part.Size.X / 2
	self._gridOriginZ = part.Position.Z - part.Size.Z / 2
	self._gridSurfaceY = part.Position.Y + part.Size.Y / 2
	local xCells = math.ceil(part.Size.X / CONFIG.CELL_SIZE)
	local zCells = math.ceil(part.Size.Z / CONFIG.CELL_SIZE)

	for x = 0, xCells - 1 do
		for z = 0, zCells - 1 do
			self._validCells[self:_gridKeyfromCoords(x, z)] = true
		end
	end
end

function GridController:GetFootPrintStart(position: Vector3, sizeX: number?, sizeZ: number?): (number, number)
	local halfX = (sizeX or 1) * CONFIG.CELL_SIZE / 2
	local halfZ = (sizeZ or 1) * CONFIG.CELL_SIZE / 2
	local startX = math.floor((position.X - self._gridOriginX - halfX) / CONFIG.CELL_SIZE)
	local startZ = math.floor((position.Z - self._gridOriginZ - halfZ) / CONFIG.CELL_SIZE)
	return startX, startZ
end

-- ทุกช่องที่ตึกขนาดนี้กินที่
function GridController:GetCells(gridx: number, gridz: number, sizeX: number, sizeZ: number): { [string]: true }
	local cells: { [string]: true } = {}
	for x = gridx, gridx + sizeX - 1 do
		for z = gridz, gridz + sizeZ - 1 do
			cells[self:_gridKeyfromCoords(x, z)] = true
		end
	end
	return cells
end

function GridController:CanPlaceAt(
	gridx: number,
	gridz: number,
	sizeX: number,
	sizeZ: number,
	ignoreCells: { [string]: true }?
): boolean
	for key in self:GetCells(gridx, gridz, sizeX, sizeZ) do
		if not self._validCells[key] then
			return false
		end
		if self._occupiedCells[key] and not (ignoreCells and ignoreCells[key]) then
			return false
		end
	end
	return true
end

function GridController:SetOccupied(gridx: number, gridz: number, sizeX: number, sizeZ: number, isOccupied: boolean)
	for key in self:GetCells(gridx, gridz, sizeX, sizeZ) do
		local count = (self._occupiedCells[key] or 0) + (if isOccupied then 1 else -1)
		self._occupiedCells[key] = if count > 0 then count else nil :: any
	end
end

-- ที่ว่างที่ใกล้ position ที่สุด; ไม่มีเลย = คืนตำแหน่งนั้นเอง (วางไม่ได้)
function GridController:FindFreeSpot(position: Vector3, sizeX: number, sizeZ: number): (number, number)
	local gridx: number, gridz: number = self:GetFootPrintStart(position, sizeX, sizeZ)
	for radius = 0, CONFIG.SEARCH_RADIUS do
		for x = -radius, radius do
			-- เฉพาะขอบของวง ข้างในค้นไปแล้วในรอบก่อน
			local step = if math.abs(x) == radius then 1 else radius * 2
			for z = -radius, radius, step do
				if self:CanPlaceAt(gridx + x, gridz + z, sizeX, sizeZ) then
					return gridx + x, gridz + z
				end
			end
		end
	end
	return gridx, gridz
end

--Api
function GridController:GetPlayerFolder()
	return self._PlayerFolder
end

function GridController:Init()
	--[[ In production
	    wait for Server Send Folder that no owner for player to render Grid
	--]]

	self._Structure = Workspace:WaitForChild("Map", 30):WaitForChild("Structure", 30)
	if not self._Structure then
		warn("[GridController] Structure folder not found in Workspace.Map")
		return
	end
end

function GridController:Start()
	EventBus:On(Events.S2C_ASSING_ZONE_OWNER, function(data)
		self._PlayerFolder = self._Structure:WaitForChild(data.FolderName, 30)
		if not self._PlayerFolder or not self._PlayerFolder:IsA("Folder") then
			warn(`[GridController] Player folder not found for folder: {data.FolderName}`)
			return
		end
		self._GridPart = self._PlayerFolder:WaitForChild("GridPart", 30):WaitForChild(CONFIG.GRID_PART, 30)
		if not self._GridPart or not self._GridPart:IsA("BasePart") then
			warn(`[GridController] Grid part not found for folder: {data.FolderName}`)
			return
		end

		self:RegisterZone(self._GridPart) -- ก่อนประกาศ: คนที่ฟังอยู่จะวาดฐานทันที
		EventBus:Emit(Events.LOCAL_FOLDER_READY, {
			Folder = self._PlayerFolder,
		})
	end)
end

return GridController.new()
