-- ジュノ上層

local M = { id = 244 }

M.routes = {
    -- HP (E)
    marble = {
	{x=-100,y=167.6,z=0,desc="限定酒場マーブルブリッジ"},
	{x=-68.3,y=110.9}, {x=-72.1,y=105.8}, {x=-95.9,y=92},
	{a="f8touch"}
    },
    bata = {
	{x=-100,y=167.6,z=0,desc="バタリアへ出る"},
	{x=-98,y=170}, {x=-98,y=174}, {x=-102,y=183},
	{x=-103.6,y=187.9,z=0}, {}
    },
    eli = {
	{x=-100,y=167.6,z=0,desc="Elijah"},
	{x=-83,y=159,d=1,z=0},
	{target="Elijah"}, {a="touch"}
    },
    pec = {  -- 外に出る
	{x=-100,y=167.6,z=0,desc="外に出る(奇妙へ)"},
	{x=-98,y=172}, {x=-103.6,y=187.9,z=0}, {}
    },
    -- HP (A)
    bru = {
	{x=-52,y=15,z=1,desc="Brutus(チョコボ厩舎)"},
	{x=-52,y=23}, {x=-49,y=31}, {x=-47,y=38},
	{x=-58,y=75,z=0}, {x=-57,y=77,z=0},
	-- 階段を降りる
	{x=-43,y=86,z=8}, {x=-43,y=90,z=8},
	{x=-46,y=95,z=8}, {x=-49,y=96,z=8.2},
	{x=-53,y=94,z=8.2}, {x=-56,y=96,z=8.2,d=1},
	{touch="Brutus"}
    },
    mon = {
	{x=-52,y=15,z=1,desc="医者モンブロー"},
	{x=-60,y=15}, {x=-63,y=11},
	{x=-60,y=6.5}, {a="opendoor"}, {x=-57,y=3}, {x=-50,y=3},
	{x=-45,y=0,z=-0.5}, {target="Monberaux"}, {a="touch"},
    },
}

M.essential_points = {
    hp1E = {x=-100,y=167.6,z=0},
    from_bata = {x=-103.6,y=187.9,z=0},
}

M.automatic_routes = {
    hp1E = {
	{ route="eli" }, -- Elijah
	{ route="pec", contents="Peculiar"},
    },
}

return M
