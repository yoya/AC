-- 南グスタベルグ

local M = { id = 107 }

M.routes = {
    maw = {
	{x=339.9,y=-674.6,z=0,desc="アビセア扉"}, {wait=2},
        {target="Cavernous Maw"},
	{a="touch"}, {wait=1}, {a="up"}, {a="touch"}
    },
}

M.essential_points = {
    from_jueno = {x=339.9,y=-674.6,z=0},
}

M.automatic_routes = {
    from_jueno = { route="maw" },
}

return M
