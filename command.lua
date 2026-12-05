-- Command

local M = {}

-- 直接 send_command を呼ぶと文字化けするのでラッパーを用意
-- 直近に送ったコマンド { {t=os.clock(), c=コマンド}, ... }。
-- outgoing/chunk の計装が、エラーメッセージの直前に何を送ったか出すのに使う
M.recent = {}
local RECENT_SEC = 3

function M.send(c)
    local now = os.clock()
    table.insert(M.recent, { t=now, c=c })
    while #M.recent > 0 and now - M.recent[1].t > RECENT_SEC do
	table.remove(M.recent, 1)
    end
    local s = windower.to_shift_jis(c)
    windower.send_command(s)
end

return M
