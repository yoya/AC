--- packets で送受信する関数はここ

local M = {}

require('pack')  -- 文字列の :pack

local control = require 'control'
local runner = require 'runner'
local keyboard = require 'keyboard'
local utils = require 'utils'
local io_chat = require 'io/chat'

-- incoming 0x058 (Assist Response) でターゲットを合わせる。
-- https://github.com/DiscipleOfEris/Assist/blob/master/assist.lua
--
-- libs/packets/fields.lua の 0x058 定義には Target Index が無く、
-- packets.new は定義に無いキーを黙って捨てるので、packets 経由では
-- mob.index が常に 0 で注入されていた。ここだけバイト配置を直接書く。
--   00 ヘッダ (id 9bit | size 7bit | sequence 16bit)
--   04 Player ID     (unsigned int)
--   08 Target ID     (unsigned int)
--   0C Player Index  (unsigned short)
--   0E Target Index  (unsigned short)
local ASSIST_ID = 0x058
-- size は dword 単位。4 dword = 16 バイト。b9b7H なので size は 9bit 左シフト
local ASSIST_HEADER = ASSIST_ID + 4 * 0x200
local ASSIST_SIZE = 16  -- ヘッダ 4 + 本体 12

-- 数字付きの書式 ('I3H2' 等) は使わない。Windower の pack は数字の意味が
-- 書式ごとに違う (libs/packets.lua の b9 はビット幅、make_pack_string の
-- S8 はバイト長、I3 は繰り返し数) 上に、'I3' の解釈を確かめられる用例が
-- addons/ 配下に他に 1 つも無い。もし「3 バイトの int」と解釈されていると、
-- 引数が 2 個しか消費されず 5 バイトの壊れたパケットが飛ぶ。
-- 単体の 'I' と 'H' は libs/packets.lua が実際に使っていて解釈が揺れない。
--
-- libs/packets.build と同じバイト列になる (あちらは本体 10 バイトを 12 に
-- 詰めて size = 1 + 12/4 = 4。ここは 0x0E に Target Index を書く分だけ違う)
local build_assist = function(player, mob)
    return ('I'):pack(ASSIST_HEADER) ..  -- 00 ヘッダ
	('I'):pack(player.id) ..         -- 04 Player ID
	('I'):pack(mob.id) ..            -- 08 Target ID
	('H'):pack(player.index) ..      -- 0C Player Index
	('H'):pack(mob.index)            -- 0E Target Index
end

M.target_by_mob = function(mob)
    if mob == nil then
	print(debug.traceback())
	return false
    end
    local player = windower.ffxi.get_player()
    if player == nil then
	return false
    end
    local data = build_assist(player, mob)
    if #data ~= ASSIST_SIZE then
	-- 出たらここが原因。壊れたパケットは撃たない
	io_chat.errorf("io/net: 0x058 の組み立てが %d バイト (%d のはず)",
		       #data, ASSIST_SIZE)
	return false
    end
    if control.debug then
	io_chat.printf("io/net: 0x058 [%s] -> %s idx:%d",
		       (data:gsub(".", function(c)
				     return string.format("%02X ", c:byte())
				 end)),
		       tostring(mob.name), mob.index)
    end
    windower.packets.inject_incoming(ASSIST_ID, data)
    return true
end

-- ターゲットが一致するまで tab を押し直す。
-- 対象がターゲット不能になると無限に押し続けるので上限を設ける。
-- 1 回 = <t> の反映待ち 0.5 + 0.1 + tab キー 0.5 + 0.1 = 約 1.2 秒。x 20 = 約 24 秒
local TARGET_RETRY_MAX = 20

-- running: 続けてよいかを返す関数。省くと control.auto を見る
M.target_by_mob_ex = function(mob, running)
    running = running or function() return control.auto end
    M.target_by_mob(mob)
    local retry = 0
    while running() do
	retry = retry + 1
	if retry > TARGET_RETRY_MAX then
	    io_chat.warnf("target_by_mob_ex: %s を掴めないので諦める",
			  mob and mob.name or "(nil)")
	    return false
	end
	-- <t> に反映されるまでの待ち。0.4 秒では合わずに tab を押す事が多かった
	-- (ac runner stat で 48 回中 44 回) ので 0.5 秒にした
	runner.wait(0.5)
	local m = windower.ffxi.get_mob_by_target("t")
	if m ~= nil then
	    -- print("m.index ~= mob.index", m.index, mob.index)
	end
	if m == nil or m.index ~= mob.index then
	    -- print("tab")
	    utils.target_lockon(false)
	    runner.wait(0.1)
	    keyboard.push_keys({"tab"})
	    M.target_by_mob(mob)
	    runner.wait(0.1)
	else
	    -- print("mob match")
	    return true
	end
    end
    return false
end

-- get_mob_by_name は同名の先頭を返すだけで、ターゲット不能な同名の
-- エンティティを掴むことがある。同名の中からターゲット可能で一番近いものを選ぶ。
M.find_mob_by_name = function(name)
    local mob = nil
    local mob_d2 = nil
    local count = 0
    -- m.distance はゲームが描画中の NPC しか更新せず、ワープ後に前の場所の
    -- 値が残る事がある (離れた同名の Waypoint が valid で距離 1.4 に見えて、
    -- 本物より先に選ばれた)。NPC の座標は動かないので、今の位置から測る
    local me = windower.ffxi.get_mob_by_target("me")
    for _, m in pairs(windower.ffxi.get_mob_array()) do
	if m.name == name then
	    count = count + 1
	    local d2 = m.distance
	    if me ~= nil and m.x ~= nil and m.y ~= nil then
		d2 = (m.x - me.x)^2 + (m.y - me.y)^2
	    end
	    if control.debug then
		io_chat.printf("io/net.find_mob_by_name: %s idx:%d valid:%s dist:%.1f (報告 %.1f)",
			       name, m.index, tostring(m.valid_target),
			       math.sqrt(d2), math.sqrt(m.distance))
	    end
	    if m.valid_target and (mob == nil or d2 < mob_d2) then
		mob = m
		mob_d2 = d2
	    end
	end
    end
    if mob == nil then
	print("io/net.find_mob_by_name no valid target name:"..name..
	      " (同名 "..count.." 体)")
    end
    return mob
end

M.target_by_mob_name = function(name)
    local mob = M.find_mob_by_name(name)
    if mob == nil then
	return false
    end
    return M.target_by_mob(mob)
end

M.target_by_mob_id = function(mobId)
    local mob = windower.ffxi.get_mob_by_id(mobId)
    if mob == nil then
	print("io/net.target_by_mob_id mob not found by id:", mobId)
	return false
    end
    return M.target_by_mob(mob)
end

M.target_by_mob_index = function(mobIndex)
    if control.debug then
	print("WARNING: io/net.target_by_mob_index:", mobIndex)
    end
    if mobIndex == 0 then
        print("ERROR: io/net.target_by_mob_index mobIndex:", mobIndex)
        return
    end
    local mob = windower.ffxi.get_mob_by_index(mobIndex)
    if mob == nil then
	print("io/net.target_by_mob_index mob not found by index:", mobIndex)
        return
    end
    M.target_by_mob(mob)
end

return M
