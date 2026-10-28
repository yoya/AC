-- ウィンダス水の区〔Ｓ〕

local M = { id = 94 }

M.routes = {
    -- HP#1
    velda = {  -- 石の区の交通止めの場所
	{x=-32,y=130.7,z=-5,desc="Velda-Galda(石の区手前)"},
	{x=-38,y=126}, {x=-37,y=101}, {x=-30,y=90},
	{x=-16,y=86}, {x=-6,y=70},
	-- だいたい共通
	{x=1,y=52}, {x=34,y=49}, {x=71,y=30}, {x=85,y=31},
	{x=136.4,y=60.3}, {touch="Velda-Galda"}
    },
    roma = {
	{x=-32,y=130.7,z=-5,desc="Romaa Mihgo"},
	{x=-38,y=126}, {x=-37,y=101}, {x=-30,y=90},
	{x=-16,y=86}, {x=-6,y=70},
	-- だいたい共通
	{x=-5,y=44}, {x=-9,y=0}, {x=-9,y=-12},
	{x=-3,y=-24,d=1}, {touch="Romaa Mihgo"}
    },
}

M.essential_points = {
    hp1 = {x=-32,y=130.7,z=-5},
}

M.automatic_routes = {
}

return M
