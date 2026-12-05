local M = {}

local packets = require('packets')

local zone_zonein = require('zone/zonein')
local io_chat = require('io/chat')
local command = require('command')
local incoming_text = require('incoming/text')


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

-- 計装: 直前に送ったパケット。「そのコマンドは実行できない」「近づかないと」が
-- 何に対して出たかを調べる。{ {t=os.clock(), id=, desc=}, ... }
local recent = {}
local RECENT_SEC = 3
local QUIET = { [0x015]=true, [0x016]=true }  -- 常時送っているもの

local function describe(id, data)
    if id == 0x01A then
	local p = packets.parse('outgoing', data)
	return string.format("action category=%d param=%d target_index=%d",
			     p['Category'], p['Param'], p['Target Index'])
    elseif id == 0x050 then
	local p = packets.parse('outgoing', data)
	return string.format("equip slot=%d bag=%d item_index=%d",
			     p['Equip Slot'], p['Bag'], p['Item Index'])
    end
    return ""
end

local function record(id, data, injected)
    if QUIET[id] then
	return
    end
    local now = os.clock()
    table.insert(recent, { t=now, id=id, injected=injected, desc=describe(id, data) })
    while #recent > 0 and now - recent[1].t > RECENT_SEC do
	table.remove(recent, 1)
    end
end

-- label に元のメッセージを入れない。add_to_chat した文字列も incoming text
-- として届くので、同じキーワードを含むとこのリスナが自分を呼び続ける
local function dump_recent(label)
    local now = os.clock()
    io_chat.warnf("計装[%s]: 直前 %d 秒に送ったもの", label, RECENT_SEC)
    for _, r in ipairs(command.recent) do
	if now - r.t <= RECENT_SEC then
	    io_chat.printf("  -%.2fs command %s", now - r.t, r.c)
	end
    end
    for _, r in ipairs(recent) do
	if now - r.t <= RECENT_SEC then
	    io_chat.printf("  -%.2fs 0x%03X%s %s", now - r.t, r.id,
			   r.injected and " (inject)" or "", r.desc)
	end
    end
end

incoming_text.add_listener("そのコマンドは実行できない", function()
    dump_recent("時間をおいて")
end)
incoming_text.add_listener("近づかないとコマンドが実行できない", function()
    dump_recent("近づかないと")
    local t = windower.ffxi.get_mob_by_target("t")
    local me = windower.ffxi.get_mob_by_target("me")
    if t ~= nil then
	-- mob.distance は距離の 2 乗
	io_chat.printf("  <t> %s idx=%d 距離=%.1f model_size=%.1f status=%d 自分status=%d",
		       t.name, t.index, math.sqrt(t.distance), t.model_size, t.status,
		       me ~= nil and me.status or -1)
    end
end)

function M.outgoing_handler(id, data, modified, injected, blocked)
    record(id, data, injected)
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
