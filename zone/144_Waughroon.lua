-- ワールンの祠

local M = { id = 144 }

M.routes = {
    bc1 = {
	{x=-262.1,y=-139.9,z=60.3,desc="BC入口1"},
	{x=-200,y=-142,z=58.4},
    },
    bc2 = {
	{x=-61.9,y=20.1,z=0.3,desc="BC入口2"},
	{x=0,y=18,z=-1.6},
    },
}

M.essential_points = {
    bc_in1 = {x=-262.1,y=-139.9,z=60.3},
    bc_in2 = {x=-61.9,y=20.1,z=0.3},
}


M.automatic_routes = {
    bc_in1 = { route="bc1"},
    bc_in2 = { route="bc2"},
}

return M
