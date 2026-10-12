-- サンドリア港

local M = { id = 232 }

M.routes = {
    greeter = {  -- ログポ交換
	{x=49,y=-106,z=-12,desc="Greeter Moogle(ログポ交換)"},
	{x=66,y=-123,d=2}, {x=67,y=-128,d=1},
	{x=65,y=-127,z=-16,d=1},
	{touch="Greeter Moogle"}-- , {a="touch"}
    },
    mogshop = {
	{x=49,y=-106,z=-12,desc="モグ販売"},
	{x=50,y=-112,z=-12}, {target="Curio Vendor Moogle"},
	{a="touch"}
    },
}

M.essential_points = {
    hp2_M = {x=49,y=-106,z=-12},
}

M.automatic_routes = {
    hp2_M = {
	{ route="mogshop", contents="idle" },
	{ route="greeter", contents="loginpoint" },
    },
}

return M
