-- 生贄の間

local M = { id = 163 }

M.routes = {
    door = {
	-- {x=-260,y=279.9,z=-32,desc="BC のドア"},
	{x=316.8,y=340,z=0,desc="BC のドア"},
	{x=302,y=344}, {x=300,y=351,z=0,d=1},
	{target="Mahogany Door"}
    },
    bc = {
	{x=-260,y=279.9,z=-32, desc="BC入口2"},
	{x=-263,y=296}, {x=-271,y=310}, {faith="balance"}
    },
}

M.essential_points = {
    entrance = {x=316.8,y=340,z=0},
    bc_in = {x=-260,y=279.9,z=-32},
}

M.automatic_routes = {
    entrance = { route="door" },
    bc_in = { route="bc" },
}

return M
