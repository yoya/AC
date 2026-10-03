-- グスタフの洞門

local M = { id = 212 }

M.routes = {
    unity_warp = {
	{x=-60,y=-119,z=-10,desc="ユニティワープ"}, {wait=3}, {faith="balance"},
    },
    g6 = {
	{x=-60,y=-119,z=-10,desc="[G-6]???"}, {x=-61,y=-111}, {faith="balance"},
	{x=-64,y=-104}, {x=-85,y=-100}, {x=-92,y=-96},
	{x=-96,y=-89}, {x=-99,y=-36}, {x=-104,y=-27},
	{x=-108,y=-23}, {x=-133,y=-22}, {x=-164,y=-20},
	{x=-169,y=-12}, {x=-177,y=-9}, {x=-181,y=15},
	{x=-175,y=27}, {x=-121,y=75}, {x=-102,y=103},
	{x=-100,y=123}, {x=-94,y=144}, {x=-90,y=161},
	{x=-91,y=169}, {x=-114,y=192}, {x=-137,y=197},
	{x=-130,y=218}, {x=-131,y=250}, {touch="???"}
    }
}

M.essential_points = {
    unity_warp = {x=-60,y=-119,z=-10},
}

M.automatic_routes = {
    unity_warp = { route="unity_warp"},
}

return M
