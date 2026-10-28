-- マウラ

local M = { id = 249 }

M.routes = {
    -- #HP(1)
    ambus = { -- アンバスケード
	{x=-12.7,y=86.3,z=-15.7,desc="Ambuscade Tome"},
	{x=-13,y=72,d=1}, {x=-16,y=69,d=2},
	{x=-21,y=64,d=2},
	{x=-27,y=56,d=1},
	{target="Ambuscade Tome"}, {a="touch"}
    },
    bubu = {
	{x=-12.7,y=86.3,z=-15.7,desc="ブブリム半島へ出る"},
	{x=-14,y=72,z=-16,d=1}, {x=-16,y=70,z=-16},
	{x=-19,y=71,z=-16},
	-- 階段を降りる
	{x=-19,y=88,z=-8}, {x=-17,y=94,z=-8},
	-- 階段を降りる
	{x=-6,y=98,z=-4}, {x=0,y=115,z=-4},
	{x=0,y=118,z=-4}, {}
    },
    -- アンバスを出たとこ
    hp1 = { -- #HP(1) へ
	{x=-34.2,y=58.1,z=-16},
	{x=-16,y=69,d=1}, {x=-13,y=72,d=1},
	{x=-13,y=85.5}, {target="Home Point #1"}
    },
}

M.essential_points = {
    hp1 = {x=-12.7,y=86.3,z=-15.7},
    from_legion = {x=-34.2,y=58.1,z=-16},
}

M.automatic_routes = {
    hp1 = { route="ambus", leader_only=true, contents="Ambus"},
}

return M
