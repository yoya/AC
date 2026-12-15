-- 敵を倒した時の処理

local M = {}

local aczone = require 'zone'
local io_chat =  require('io/chat')
local ac_record =  require('ac/record')
local task = require 'task'

-- 敵を倒した時に呼ばれる関数
function M.done()
    task.all_clear() -- 戦闘後の動きが不自然なので、一旦タスク削除
    aczone.event_handler("statprint")  -- ゾーンごとの戦闘後の表示。討伐数は KC アドオン
    ac_record.record_char()
    local player = windower.ffxi.get_player()
    if player == nil then  -- フェイルセーフ
	io_chat.error("defeated: player == nil")
	return
    end
    local jobpt = player.job_points[string.lower(player.main_job)]
    if jobpt.jp > 0 then
	local cp_jp_list = {5,25,55,95,145,205,275,355,445,545,655,775,905,1045,1195,1355,2100}
	for i, p in ipairs(cp_jp_list) do
	    if jobpt.jp_spent < p and p <= jobpt.jp_spent+jobpt.jp then
		-- io_chat.set_next_color(3) -- オレンジ
		-- io_chat.set_next_color(4) -- ピンク
		io_chat.set_next_color(8) -- 明るい赤紫
		io_chat.print("=== job point: "..p.."(clear) <= "..jobpt.jp_spent.."+"..jobpt.jp.."="..(jobpt.jp_spent+jobpt.jp))
	    end
	    if jobpt.jp_spent+jobpt.jp < p then
		io_chat.set_next_color(6)
		io_chat.print("=== job point: "..jobpt.jp_spent.."+"..jobpt.jp.."="..(jobpt.jp_spent+jobpt.jp).." < "..p.."(next)")
		break
	    end
	end
    end
end

return M
