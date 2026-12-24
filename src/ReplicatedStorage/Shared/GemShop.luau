--!strict
-- ของที่ซื้อด้วย Gems และ Gems ที่ซื้อด้วย Robux: server กับหน้าจออ่านราคาจากที่เดียวกัน
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BaseStats = require(ReplicatedStorage.Shared.BaseStats)

local GemShop = {}

-- สร้างสินค้าที่ create.roblox.com > เกมของเรา > Monetization > Developer Products แล้วเอาเลขมาใส่ที่ Id
-- Id = 0 คือยังไม่ขาย ปุ่มไม่ขึ้น; ราคา Robux ตั้งที่เว็บ เพราะแต่ละประเทศไม่เท่ากัน
-- เลิกขายแล้วอย่าลบบรรทัดทิ้ง: คนที่จ่ายไว้แต่ยังไม่ได้รับของจะไม่ได้
GemShop.PRODUCTS = {
	{ Id = 0, Gems = 80 },
	{ Id = 0, Gems = 500 },
	{ Id = 0, Gems = 1200 },
	{ Id = 0, Gems = 2500 },
} :: { { Id: number, Gems: number } }

GemShop.SHIELD = { Seconds = 24 * 3600, Price = 100 }

local RESOURCE_PER_GEM = 100

-- เติมคลังให้เต็ม: ได้กี่หน่วย ราคากี่ Gems (0, 0 = เต็มอยู่แล้ว)
function GemShop.Fill(save: any, resource: string): (number, number)
	local missing = math.max(BaseStats.Storage(save.PlayerBuildings)[resource] - save[resource], 0)
	return missing, math.ceil(missing / RESOURCE_PER_GEM)
end

return GemShop
