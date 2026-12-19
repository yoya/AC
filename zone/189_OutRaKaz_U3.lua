-- ラ・カザナル宮外郭〔Ｕ３〕
local M = { id = 189 }

function M.init(parent)
    -- ラ・カザナル宮外郭〔Ｕ２〕と同じ定義
    local zone133 = parent.zone_table[133]
    M.routes = zone133.routes
    M.essential_points = zone133.essential_points
    M.automatic_routes = zone133.automatic_routes
end


return M
