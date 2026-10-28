-- ブブリム半島

local M = { id = 118 }

M.routes = {
    maw = {  --  アビセア扉
	{x=-341.8,y=50.2,z=-24,desc="Cavernous Maw"}, {wait=2},
        {target="Cavernous Maw"},
	{a="touch"}, {wait=1}, {a="up"}, {a="touch"}
    },
    -- マウラから出たとこ
    from_mhaura_common = {
	{x=187.5,y=-223.5,z=-1.7,desc="マウラから出て門のとこまで(共通)"},
	{x=188,y=-224},	{a="mount"}, {x=182,y=-216},
	{x=171,y=-212}, {x=160,y=-192},	{x=158,y=-179,z=1},
    },
    song = {
	{x=187.5,y=-223.5,z=-1.7,desc="歌の石碑(吟遊詩人取得クエ)"},
	{x=188,y=-224},	{a="mount"}, {x=182,y=-216},
	{x=171,y=-212}, {x=160,y=-192},	{x=158,y=-179,z=1},
	-- 共通部
	{x=145,y=-172}, {x=127,y=-166}, {x=95,y=-162},
	{x=58,y=-164}, {x=27,y=-162}, {x=-27,y=-164,z=0.4},
	-- 坂を下る。ぷよがいるとこ
	{x=-38,y=-191,z=14.1}, {x=-51,y=-222}, {x=-92,y=-276},
	{x=-135,y=-331},
	-- 洞窟
	{x=-139,y=-334}, {x=-144,y=-333}, {x=-152,y=-326},
	{x=-163,y=-325}, {x=-168,y=-326}, {x=-177,y=-334},
	-- 石碑のあるエリア
	{x=-183,y=-333}, {x=-236,y=-290}, {a="dismount"},
	{x=-244,y=-282,z=16,d=1}, {touch="Song Runes"}
    },
}

M.essential_points = {
    from_jueno = {x=-341.8,y=50.2,z=-24},
    from_mhaura = {x=187.5,y=-223.5,z=-1.7},
}

M.automatic_routes = {
    from_jueno = { route="maw" },
    from_mhaura = { route="from_mhaura_common" },
    
}

return M
