-- アビセア-アルテパ

local M = { id = 218 }

function M.zone_in()
    local contents = require 'contents'
    contents.set_zone_override(contents.Abyssea)
end

M.routes = {
    conf = {
	{x=430,y=320,z=0.3}, {x=424.4,y=326.9},
	{x=410.1,y=328.6}, {x=410.4,y=330},
	{a="f8touch"}, {wait=1},
        -- ビジタントをつける
        {keys={"right", "enter", "right", "enter", "up", "enter", "up", "enter"}}, {wait=2},
        {x=412,y=293,z=-1.2}, {touch="Veridical Conflux #01"}
    },
}

M.essential_points = {
    entrance = {x=430,y=320,z=0.3},
}

M.automatic_routes = {
    entrance = { route="conf"},
}

M.essential_items = {
    3288, -- ドラグアの鱗
}

M.essential_key_items = {
    1521, -- 血まみれのドラゴンの耳
}

return M
