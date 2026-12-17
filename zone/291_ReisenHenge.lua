-- 醴泉島-秘境

local M = { id = 291 }

M.routes = {
    -- 入り口
    shift = { -- Shiftrix
	{x=-500,y=-487.7,z=-19.1}, {wait=3},
	{target="Shiftrix"}, {a="touch"}
    },
    -- Ethereal Ingress #1
    shift2 = { -- Shiftrix
	{x=-495.4,y=-476.5,z=-19.3}, {wait=3},
	{x=-500,y=-484,z=-19.4},
	{target="Shiftrix"}, {a="touch"}
    },
    -- ドメイン
    quet = {  -- Quetzalcoatl
	{x=640,y=-921,z=-372},--{x=618,y=-949,z=-371,d=2},
	--{x=620,y=-948,z=-371,d=2}, -- 右前すぎる気がする
	{x=621,y=-947,z=-371,d=2}, {faith="raise"},
	{enemy_range=20}, {puller=true}
    },
    -- Ethereal Ingress #9
    pec = {
	{x=-581,y=-1065,z=-417.4}, {x=-583,y=-1054,z=-417.4,d=1},
	{faith="balance"}
    },
    -- Ethereal Ingress
    omen = { -- Earthly Convrescence (オーメン入り口
	{x=-390.2,y=-835.1,z=-439.8},
	{x=-357.5,y=-837.7,z=-440, d=1},
	{target="Earthly Concrescence"}
    },
    -- オーメン出てから
    incant = { -- Incantrix
	{x=-378,y=-820,z=-441.3},
	{x=-361,y=-842,z=-440.3,d=1}, --  {a="f8touch"}
	{target="Incantrix"}, {a="touch"}, {wait=2}, {a="enter"}
    },
}

M.essential_points = {
    entrance = {x=-500,y=-487.7,z=-19.1},
    ingress_1 = {x=-495.4,y=-476.5,z=-19.3},
    domain = {x=640,y=-921,z=-372},
    ingress = {x=-390.2,y=-835.1,z=-439.8},
    from_omen = {x=-378,y=-820,z=-441.3},
    toad_pond = {x=-440,y=-36,z=-41.4},
    ingress_9 = {x=-581,y=-1065,z=-417.4},
}

M.automatic_routes = {
    entrance = { route="shift" },  -- Shiftrix
    ingress_1 = { route="shift2" }, -- Shiftrix
    ingress = { route="omen" },
    from_omen = { route="incant" }, -- Incantrix
    domain = { route="quet" }, -- Quetzalcoatl
    ingress_9 = { route="pec", contents="Peculiar" },
}

return M
