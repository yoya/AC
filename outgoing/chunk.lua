local M = {}

local packets = require('packets')

local zone_zonein = require('zone/zonein')


local packet_handler = { }

-- Standard Client
packet_handler[0x015] = function(packet)
    -- 一番頻繁に受け取るパケット
end

-- Zone In 3。クライアントが背景の読み込みを終えて送る、ゾーンインの最後の
-- パケット。これより前に動くと、背景が出ないまま操作不能になる事がある
packet_handler[0x011] = function(packet)
    zone_zonein.notify_done()
end

-- 計装: range (楽器) の装備変更。BRD の持ち替えが AC からだと効かず、
-- 手動の /equip なら効く (Upachan 2026-12-10)。両方で何が送られるかを比べる。
-- 生バイトで出す (packets.parse の fn が名前に変えるので、値を見たい)
local function log_equip_range(data, injected, blocked)
    if data:byte(6) ~= 2 then  -- Equip Slot。2 = range
	return
    end
    local io_chat = require 'io/chat'
    io_chat.printf("equiplog: out 0x050 index=%d slot=%d bag=%d junk=%d injected=%s blocked=%s",
		   data:byte(5), data:byte(6), data:byte(7), data:byte(8),
		   tostring(injected), tostring(blocked))
end

function M.outgoing_handler(id, data, modified, injected, blocked)
    if id == 0x050 then
	log_equip_range(data, injected, blocked)
    end
    local handler = packet_handler[id]
    --print("outgoing_handler:",id)
    local done = false
    if handler ~= nil then
	local packet = packets.parse('outgoing', data)
	handler(packet)
	done = true
    end
    if not done then  -- デバッグ用
	-- io_chat.print("outgoing_handler id:".. string.format("0x%03X", id))
    end
end

return M
