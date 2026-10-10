-- 王の間

local M = { id = 165 }

M.routes = {
    king = {
	{x=114.3,y=-0.5,z=-6.1,desc="王の間"},
	{x=100,y=0,d=1}, {x=50,y=0,d=1}, {x=0,y=0,d=1},
	{x=-45,y=0,d=1}, {x=-114,y=0,z=-6.1,d=1},
	{target="Throne Room"}
    },
    bc1 = {
	{x=-441.6,y=-240.2,z=-167,desc="BC入口1"}, {x=-443,y=-240.2,z=-167},
	{faith="balance"}
    },
    bc2 = {
	{x=-761.5,y=-480.2,z=-407,desc="BC入口2"}, {x=-763,y=-480.2,z=-407},
	{faith="balance"}
    },
}

M.essential_points = {
    entrance = {x=114.3,y=-0.5,z=-6.1},
    bc_in1 = {x=-441.6,y=-240.2,z=-167},
    bc_in2 = {x=-761.5,y=-480.2,z=-407},
    bc_out = {x=90.4,y=-0.1,z=-5.7},
}

M.automatic_routes = {
    entrance = { route="king" },
    bc_out = { route="king" },
    bc_in1 = { route="bc1" },
    bc_in2 = { route="bc2" },
}

return M
