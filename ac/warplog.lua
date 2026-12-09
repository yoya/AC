-- 計装: ワープギミック (HP / WP / 本 / クルオワープ) を手で操作した時の
-- パケットをチャットに出す。リーダーが手でワープ先を選んだ時に、メンバーも
-- 同じ所へワープさせる為の材料 (メニューの番号や選択の値がギミック毎に違う
-- ので、推測で作らず実機の値を見る)。作り終えたら外す
--
-- 出すもの:
--   in  0x032 / 0x034: メニューが開いた (NPC, Menu ID, Menu Parameters)
--   in  0x05C:         メニューの途中で届く値 (Menu Parameters)
--   out 0x05B:         メニューの選択 (Option Index, _unknown1, Automated Message)
--   out 0x05C:         ワープの要求 (座標, Menu ID)
--   in  0x052:         メニューが閉じた

local M = {}

local packets = require 'packets'
local io_chat = require 'io/chat'

local WARP_GIMMICK_NAMES = { "Home Point", "Waypoint", "Survival Guide",
			     "Veridical Conflux" }

-- メニューを開いているワープギミックの id。開いていなければ nil
local menu_npc = nil

local function is_warp_gimmick(name)
    for _, n in ipairs(WARP_GIMMICK_NAMES) do
	if name ~= nil and string.find(name, n, 1, true) then
	    return true
	end
    end
    return false
end

local function hex(s)
    return (s:gsub(".", function(c) return string.format("%02X ", c:byte()) end))
end

local function npc_name(id)
    local mob = windower.ffxi.get_mob_by_id(id)
    return mob ~= nil and mob.name or "?"
end

function M.on_incoming(id, data)
    if id == 0x032 or id == 0x034 then
	local p = packets.parse('incoming', data)
	local name = npc_name(p['NPC'])
	if not is_warp_gimmick(name) then
	    menu_npc = nil
	    return
	end
	menu_npc = p['NPC']
	io_chat.printf("warplog: in 0x%03X %s id=%d index=%d zone=%d menu=%d unk1=%s",
		       id, name, p['NPC'], p['NPC Index'], p['Zone'], p['Menu ID'],
		       tostring(p['_unknown1']))
	if id == 0x034 then
	    io_chat.printf("warplog:   params %s", hex(p['Menu Parameters']))
	end
    elseif menu_npc == nil then
	return
    elseif id == 0x05C then
	local p = packets.parse('incoming', data)
	io_chat.printf("warplog: in 0x05C params %s", hex(p['Menu Parameters']))
    elseif id == 0x052 then
	io_chat.printf("warplog: in 0x052 %s", hex(data:sub(5, 12)))
	menu_npc = nil
    end
end

function M.on_outgoing(id, data)
    if menu_npc == nil then
	return
    end
    if id == 0x05B then
	local p = packets.parse('outgoing', data)
	io_chat.printf("warplog: out 0x05B target=%d option=%d unk1=%d index=%d auto=%s unk2=%d zone=%d menu=%d",
		       p['Target'], p['Option Index'], p['_unknown1'], p['Target Index'],
		       tostring(p['Automated Message']), p['_unknown2'], p['Zone'], p['Menu ID'])
    elseif id == 0x05C then
	local p = packets.parse('outgoing', data)
	io_chat.printf("warplog: out 0x05C x=%.3f z=%.3f y=%.3f target=%d unk1=%d zone=%d menu=%d index=%d rot=%d",
		       p['X'], p['Z'], p['Y'], p['Target ID'], p['_unknown1'], p['Zone'],
		       p['Menu ID'], p['Target Index'], p['Rotation'])
    end
end

return M
