local M = {}

local acitem = require 'item'

-- ac cont level の度に、手持ちの食事を出す
function M.contents_set()
    local item_list = {
	5190, -- カルボナーラ
	6063, -- フルーツパフェ
	5777, -- ペアクレープ
    }
    acitem.show_own_items(item_list)
end
    
return M
