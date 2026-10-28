-- バルクルム砂丘

local M = { id = 103 }

M.routes = {
    maw = {
	{x=365.2,y=-119.5,z=-0.1,desc="アビセア扉"}, {wait=2},
        {touch="Cavernous Maw"}, {wait=1}, {a="up"}, {a="touch"}
    },
    song = {
	{x=-772.1,y=18.9,z=-7.4,desc="歌の石碑(吟遊詩人取得クエ)"},
	{x=-783,y=22}, {a="mount"}, {x=-796,y=21}, {x=-803,y=22},
	{x=-807,y=26}, {x=-808,y=30}, {x=-806,y=38}, {x=-792,y=61},
	-- 洞窟を出る
	{x=-788,y=73}, {x=-774,y=92}, {x=-725,y=101}, {a="dismount"},
	{x=-721,y=102,z=-7.1}, {touch="Song Runes"}
    },
}

M.essential_points = {
    from_jueno = {x=365.2,y=-119.5,z=-0.1},
    from_gustav = {x=-772.1,y=18.9,z=-7.4},
}

M.automatic_routes = {
    from_jueno = { route="maw" },
    from_gustav = { route="song" },
}

return M

