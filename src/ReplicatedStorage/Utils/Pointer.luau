--!strict
-- นิ้วบนจอกับปุ่มซ้ายของเมาส์ใช้แทนกันได้ทั้งเกม (ฝั่ง client เท่านั้น)
local Pointer = {}

function Pointer.IsPress(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

-- input นี้มาจากนิ้วหรือเมาส์เดียวกับที่กด pressed ไว้หรือเปล่า
-- นิ้วหนึ่งใช้ InputObject เดียวตั้งแต่แตะจนปล่อย แต่เมาส์ขยับมาเป็นอีก object
-- และ Position ของปุ่มเมาส์ไม่เปลี่ยนเลยหลังกด: อยากรู้ว่าอยู่ไหนให้จำจาก InputChanged
function Pointer.IsFrom(input: InputObject, pressed: InputObject): boolean
	if pressed.UserInputType == Enum.UserInputType.Touch then
		return input == pressed
	end
	return input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.MouseButton1
end

return Pointer
