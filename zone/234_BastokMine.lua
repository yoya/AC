-- バストゥーク鉱山区

local M = { id = 234 }

M.routes = {
    -- HP#1 (A)
    gumba = {
	{x=38.2,y=-42.6,z=0,desc="Gumbah(子供のガルカ)"}, {x=33,y=-39},
	{x=28,y=-28}, {x=23,y=-25.5}, {x=-3,y=-24}, {x=-4,y=-22},
	{x=-5,y=-5}, {x=-4,y=8.5}, {x=-2,y=10}, {x=8,y=10},
	{x=56,y=6}, {x=58.5,y=4}, {x=58,y=-11}, {x=56,y=-13},
	{x=51,y=-13}, {x=50,y=-15}, {a="opendoor"}, {x=50,y=-18},
	{x=53,y=-28}, {x=53.4,y=-34.8}, {a="f8touch"}
    },
    zeruhn = {
	{x=38.2,y=-42.6,z=0,desc="ツェールン鉱山"}, {x=33,y=-39},
	{x=28,y=-28}, {x=23,y=-25.5}, {x=-37,y=-24},
	{x=-51,y=-13}, {x=-57,y=-10}, {x=-98,y=-9}, {x=-143,y=-23},
	-- 坂を上る
	{x=-154,y=-37,z=0}, {x=-160,y=-38,z=0},
	{x=-170,y=-18,z=-6.8}, {x=-173,y=-16,z=-7.5},
	{x=-180,y=-16,z=-8,3}, {x=-185,y=-22,z=-8.5},
	{x=-190,y=-22}, {}
    },
    med = {
	{x=38.2,y=-42.6,z=0,desc="Medicine Eagle(バストゥークM)"}, {x=33,y=-39},
	{x=28,y=-28}, {x=23,y=-25.5}, {x=-3,y=-24}, {x=-4,y=-22},
	{x=-5,y=-5},
	-- ここまで Gumba と共通
	{x=-6,y=16}, {x=-13,y=25}, {x=-14,y=34}, {x=-16,y=36},
	{x=-21,y=37}, {x=-39,y=37.5},{x=-39,y=39,d=1},
	{touch="Medicine Eagle"},
    },
    diver = {
	{x=38.2,y=-42.6,z=0,desc="ダイバージェンス"}, {x=9.4,y=-115.2,z=0},
	{target="Enigmatic Footprints #1"}
    },
    -- HP#3
    tall = {
	{x=86,y=1,z=7,desc="Tall Mountain"},
	{x=73,y=-9,z=7,d=1}, {touch="Tall Mountain"},
    },
}

M.essential_points = {
    hp1_A = {x=38.2,y=-42.6,z=0},
    hp3 = {x=86,y=1,z=7},
}

M.automatic_routes = {
    -- hp1_A = { route="gumba" },
    -- hp1_A = { route="diver", leader_only=true },
}

return M
