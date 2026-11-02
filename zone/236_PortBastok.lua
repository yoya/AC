-- バストゥーク港

local M = { id = 236 }

M.routes = {
    -- HP#1(E)
    trial = {
	{x=125,y=7,z=8.5,desc="召喚の試練"},
	{x=76,y=-32,d=1}, {x=50,y=-44}, {x=43,y=-44},
	{x=33,y=-45},
	{x=33,y=-42,z=7.5}, {a="f8touch"}
    },
    vale = {
	{x=125,y=7,z=8.5,desc="Valeriano (バレリアーノ一座)"},
	{x=97,y=-58,z=8.5}, {touch="Valeriano"}
    },
    -- HP#3
    kaede = { -- #3からカエデの家
	{x=-126,y=11,z=-6}, {x=-131,y=3,z=-6,d=1}, {x=-130,y=-1,z=-6,d=1},
	{x=-121,y=-10,z=-1.3,d=1}, {x=-113,y=-6,z=-1,d=2}, {x=-100,y=7,d=1},
	{x=-81,y=14,d=1}, {x=-15,y=14,d=1}, {x=29,y=14,z=-2.1,d=1},
	{x=33,y=14,z=-2,d=1}, {x=38,y=18,z=-4.1,d=1}, {x=37,y=44,z=-6.1,d=1},
	{x=42,y=54.5}, {a="opendoor"}, {x=42,y=58}, {x=41.9,y=63.6}
    },
    nica = {
	{x=125,y=7,z=8.5,desc="Nicadio(ガード？)"},
	{x=127,y=0}, {x=141,y=-12}, {touch="Nicadio"}
    },
    arg = {
	{x=125,y=7,z=8.5,desc="Argus(ガード？)"},
	{x=127,y=0}, {x=128,y=-1}, {touch="Argus"}
    },
}

M.essential_points = {
    hp1 = {x=125,y=7,z=8.5},
}

M.automatic_routes = {
    hp1 = { route="arg", contents="Mission" },
}

return M
