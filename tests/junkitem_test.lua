package.path = package.path .. ";../?.lua"

local utils = require 'utils'
local io_console = require 'io/console'
-- JunkItems は item/data ではなく item/junk 側にある
local item_junk = require 'item/junk'
local JunkItems = item_junk.JunkItems
io_console.print(JunkItems)
io_console.print(utils.table.contains(JunkItems, 4164))

-- クリスタルはモグ預けの量で売るか決める。0x118 (預け数を含まない
-- char update) で売る側に入れていた不具合の回帰テスト
do
    local W = 4101 -- 水のクリスタル
    assert(item_junk.SellItemIdSet[W] == nil, "初期は売らない")
    item_junk.char_update_handler({ hallmark = 1 })           -- 0x118
    assert(item_junk.SellItemIdSet[W] == nil, "預け数の無いイベントでは判断しない")
    item_junk.char_update_handler({ water_crystals = 4600 })  -- 溢れそう
    assert(item_junk.SellItemIdSet[W] == true and item_junk.JunkItemIdSet[W] == true)
    item_junk.char_update_handler({ water_crystals = 4600 })  -- 二重に積まない
    local n = 0
    for _, id in ipairs(item_junk.JunkItems) do
	if id == W then n = n + 1 end
    end
    assert(n == 1, n)
    item_junk.char_update_handler({ water_crystals = 100 })   -- 減った
    assert(item_junk.SellItemIdSet[W] == nil and item_junk.JunkItemIdSet[W] == nil)
    print("crystal sell decision ok")
end
