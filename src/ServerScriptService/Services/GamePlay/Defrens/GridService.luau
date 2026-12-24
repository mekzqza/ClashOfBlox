--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local ServerScriptService = game:GetService("ServerScriptService")

local Events = require(ReplicatedStorage.Shared.Events)
local EventBus = require(ReplicatedStorage.SystemsShared.EventBus)
local IdempotentGuard = require(ServerScriptService.Utils.IdempotentGuard)

local idempotentGuard = IdempotentGuard.new("GridService")

local CONFIG = {
	CELL_SIZE = 4,
	GRID_PART = "LogicPart",
}

local GridService = {}
GridService.__index = GridService
function GridService.new()
	local self = setmetatable({}, GridService)
	self._Structure = nil :: Folder?
	self._PlayerStore = {} :: { [Player]: string }
	self._GridStore = {} :: { [string]: { gridPart: BasePart, owner: Player? } }
	self._waiting = {} :: { Player } -- เข้ามาตอนเขตเต็ม คนมาก่อนได้ก่อน
	self._validCells = {} :: { [string]: { [string]: true } }
	self._occupiedCells = {} :: { [string]: { [string]: true } }
	return self
end

function GridService:_AssignOwner(folderName: string, player: Player)
	if not self._GridStore[folderName] then
		warn(`[GridService] ❌ Invalid folderName: {folderName}`)
		return
	end
	self._GridStore[folderName].owner = player
	self._PlayerStore[player] = folderName
	EventBus:Emit(Events.S2C_ASSING_ZONE_OWNER, { Player = player, FolderName = folderName })
end

-- เรียกซ้ำได้: คนที่มีเขตหรือเข้าคิวอยู่แล้วไม่ได้เพิ่ม
function GridService:_join(player: Player)
	if self._PlayerStore[player] or table.find(self._waiting, player) then
		return
	end
	local count = 0
	for folderName, zone in self._GridStore do
		if not zone.owner then
			self:_AssignOwner(folderName, player)
			return
		end
		count += 1
	end
	table.insert(self._waiting, player)
	EventBus:Emit(Events.S2C_NOTICE, {
		Player = player,
		Text = "Every base here is taken. You get the next free one",
	})
	warn(`[GridService] no base left for {player.Name}: set the place's maximum players to {count}`)
end

function GridService:_leave(player: Player)
	local index = table.find(self._waiting, player)
	if index then
		table.remove(self._waiting, index)
	end
	local folderName = self._PlayerStore[player]
	if not folderName then
		return
	end
	self._PlayerStore[player] = nil
	self._GridStore[folderName].owner = nil
	local nextPlayer: Player? = table.remove(self._waiting, 1)
	if nextPlayer then
		self:_AssignOwner(folderName, nextPlayer)
	end
end

function GridService:_worldToGrid(position: Vector3): string
	local gridx = math.floor(position.X / CONFIG.CELL_SIZE)
	local gridz = math.floor(position.Z / CONFIG.CELL_SIZE)
	return `{gridx},{gridz}`
end

function GridService:_RegisterZone(folderName: string, part: BasePart)
	self._validCells[folderName] = {}
	self._occupiedCells[folderName] = {}

	local origin = part.Position - (part.Size / 2)
	local xCells = math.ceil(part.Size.X / CONFIG.CELL_SIZE)
	local zCells = math.ceil(part.Size.Z / CONFIG.CELL_SIZE)

	for x = 0, xCells - 1 do
		for z = 0, zCells - 1 do
			local cellPos =
				Vector3.new(origin.X + x * CONFIG.CELL_SIZE, part.Position.Y, origin.Z + z * CONFIG.CELL_SIZE)
			local cellKey = self:_worldToGrid(cellPos)
			self._validCells[folderName][cellKey] = true
		end
	end
end

function GridService:CanPlace(folderName: string, position: Vector3): boolean
	local cellKey = self:_worldToGrid(position)
	if not self._validCells[folderName][cellKey] then
		return false
	end
	if self._occupiedCells[folderName][cellKey] then
		return false
	end
	return true
end

-- พื้นที่ sizeX x sizeZ ที่เริ่มจากช่องนี้ อยู่ในเขตของผู้เล่นทั้งหมดไหม (พิกัดช่องนับจากมุมเขต)
function GridService:IsInZone(player: Player, gridx: number, gridz: number, sizeX: number, sizeZ: number): boolean
	local folderName = self._PlayerStore[player]
	if not folderName then
		return false
	end
	local size: Vector3 = self._GridStore[folderName].gridPart.Size
	return gridx >= 0
		and gridz >= 0
		and gridx + sizeX <= math.ceil(size.X / CONFIG.CELL_SIZE)
		and gridz + sizeZ <= math.ceil(size.Z / CONFIG.CELL_SIZE)
end

function GridService:_updateOccupy(position: Vector3, occupied: boolean)
	local data = {
		position = position,
		occupied = occupied,
	}
	EventBus:Emit(Events.LOCAL_GRIDCELL_UPDATE, data)
end

function GridService:OccupyCell(folderName: string, position: Vector3)
	local cellKey = self:_worldToGrid(position)
	if not self._validCells[folderName][cellKey] then
		return
	end

	self._occupiedCells[folderName][cellKey] = true
	self:_updateOccupy(position, true)
end

function GridService:FreeCell(folderName: string, position: Vector3)
	local cellKey = self:_worldToGrid(position)
	self._occupiedCells[folderName][cellKey] = nil
	self:_updateOccupy(position, false)
end

function GridService:SnapTogrid(gridPart: BasePart, position: Vector3): Vector3
	local gridx = math.floor(position.X / CONFIG.CELL_SIZE)
	local gridz = math.floor(position.Z / CONFIG.CELL_SIZE)
	local snappedX = (gridx + 0.5) * CONFIG.CELL_SIZE
	local snappedZ = (gridz + 0.5) * CONFIG.CELL_SIZE
	local surfaceY = gridPart.Position.Y + gridPart.Size.Y / 2
	return Vector3.new(snappedX, surfaceY, snappedZ)
end

function GridService:Init()
	if not idempotentGuard:MarkInitialized() then
		return
	end

	self._Structure = Workspace:WaitForChild("Map"):WaitForChild("Structure")
	if not self._Structure then
		warn("Structure folder not found in Workspace")
		return
	end

	for _, folders in pairs(self._Structure:GetChildren()) do
		local part = folders:FindFirstChild(CONFIG.GRID_PART, true)
		if not part or not part:IsA("BasePart") then
			warn(`Grid part not found in {folders.Name}`)
			continue
		end
		self:_RegisterZone(folders.Name, part)
		self._GridStore[folders.Name] = { gridPart = part, owner = nil }
	end
end

function GridService:Start()
	if not idempotentGuard:MarkStarted() then
		return
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		self:_leave(player)
	end)

	EventBus:On(Events.C2S_CLIENT_READY, function(request)
		self:_join(request.Player)
	end)
end

return GridService
