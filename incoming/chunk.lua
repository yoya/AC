local M = {}

local packets = require('packets')

local io_chat = require('io/chat')

local task = require('task')
local acinspect = require('inspect')
local acevent = require('event')
local battle = require('battle')
local control = require('control')

local ac_buff = require('ac/buff')
local ac_char = require('ac/char')
local ac_party = require('ac/party')
local role = require('role')
local ac_roe = require('ac/roe')
local ac_stat = require('ac/stat')

local packet_handler = { }
local res = require 'resources'
local res_name = require 'res_name'

-- PC Update (0x0DD と似てる)
packet_handler[0x00D] = function(packet)
--[[  他パーティの情報も含むので、updateParty しちゃ駄目
    local id = packet["Player"]
    local info = {
	index = packet["Index"],
	name = packet["Character Name"],
    }
    ac_party.update_party_member_info(id, info)
]]
end

-- Status flags (古くからある)
packet_handler[0x00E] = function(packet)
--    io_chat.printf("0x00E Status Flags NPC:%d Index:%d",
--		   packet["NPC"], packet["Index"])
end

-- 殴られたとみなす Category。1:通常攻撃 2:遠隔 4:魔法 11:敵の TP 技
local reactive_categories = {[1]=true, [2]=true, [4]=true, [11]=true}

-- Category 8 (詠唱) の Param
local CAST_START = 24931
local CAST_INTERRUPTED = 28787

  -- Action Message
packet_handler[0x028] = function(packet)
    local cate = packet.Category
    if cate == 1 then
	-- auto attack
    elseif cate == 3 then
	-- io_chat.print("0x028 cate:3 Weapon Skill finish")
	local player = windower.ffxi.get_player()
	if player ~= nil and packet.Actor == player.id then
	    task.on_ws_done()
	end
    elseif cate == 7 then
	-- io_chat.print("0x028 cate:7 Weapon Skill start")
	local id = packet["Actor"]
	--local target = packet["Target 1 ID"]
	--io_chat.print(target)
	acinspect.ws(id)
	local player = windower.ffxi.get_player()
	if player.id == id then
	    ac_stat.ws()
	    task.on_ws_start()
	end
    elseif cate == 4 then
	-- 詠唱の完了
	local player = windower.ffxi.get_player()
	if player ~= nil and packet.Actor == player.id then
	    task.on_magic_done()
	end
    elseif cate == 8 then
	local player = windower.ffxi.get_player()
	if player ~= nil and packet.Actor == player.id then
	    if packet.Param == CAST_START then
		task.on_magic_start(
		    res_name.spell_ja(packet["Target 1 Action 1 Param"]))
	    elseif packet.Param == CAST_INTERRUPTED then
		task.on_magic_interrupted()
	    end
	end
    else
	-- io_chat.print("XXX 0x028 cate:"..cate)
    end
    -- 敵から自分やパーティメンバーへの攻撃を覚えておく。反撃は
    -- battle.reactive_tick で。誰かが絡まれたら全員でその敵と戦う。
    -- 味方同士の回復や強化も入ってくるが、reactive_tick が敵かどうかで落とす
    if control.reactive and reactive_categories[cate] then
	local player = windower.ffxi.get_player()
	if player ~= nil then
	    for i = 1, packet["Target Count"] do
		local target_id = packet["Target "..i.." ID"]
		if target_id == player.id or ac_party.is_member_id(target_id) then
		    battle.on_attacked(packet["Actor"])
		    break
		end
	    end
	end
    end
    -- 敵がパーティの誰を攻撃しているかを覚えて、タンク役の判断に使う
    -- (role.party_tank)。通常攻撃と TP 技の 1 人目の対象だけを見る
    if cate == 1 or cate == 11 then
	local player = windower.ffxi.get_player()
	local actor = packet["Actor"]
	local target_id = packet["Target 1 ID"]
	if player ~= nil and actor ~= player.id and not ac_party.is_member_id(actor) and
	    (target_id == player.id or ac_party.is_member_id(target_id)) then
	    role.on_enemy_action(actor, target_id)
	end
    end
    -- 連携の検知。battlemod を参考にした。
    if packet["Target 1 Action 1 Added Effect Message"] ~= nil then
	local id = packet["Target 1 ID"]
	local mob = windower.ffxi.get_mob_by_target("t")
	-- 戦闘中でない恐らく他パーティが戦っている敵への連携
	if mob == nil or mob.id ~= id then
	    return
	end
	local message = packet["Target 1 Action 1 Added Effect Message"]
	if  287 < message and message < 303 then
	    acinspect.sc(message, message - 287)
	elseif 384 < message and message < 399 then
	    acinspect.sc(message, message - 384)
	elseif 766 < message and message < 769 then
	    acinspect.sc(message, message - 752)
	elseif 768 < message and message < 771 then
	    acinspect.sc(message, message - 754)
	end
    end
end

-- Action Message
-- git/Windower/Resources/resources_data/action_messages.lua
packet_handler[0x029] = function(packet)
    -- io_chat.print(packet)
    local mesg = packet.Message
    -- 自分もしくは味方が敵を倒した時の処理
    -- 自分もしくは味方が敵を倒した時の処理
    if (mesg == 6 or mesg == 20) then
	-- io_chat.print(packet)
	local actor_index = packet["Actor Index"]
	local target_index = packet["Target Index"]
	-- io_chat.print("defeated enemy: actor:"..actor_index .. " target:"..target_index)
	if not ac_party.is_member_index(actor_index) then
	    return  -- 恐らく他パーティが倒してるのでスルー
	end
	local mob = windower.ffxi.get_mob_by_index(target_index)
	if mesg == 6 then  -- defeated enemy
	    ac_stat.defeat(mob.name)
	elseif mesg == 20 then  -- falling enemy (イリュージョン)
	    ac_stat.falling(mob.name)
	    io_chat.set_next_color(3)
	    io_chat.print("XXX: action message: Fall???")
	end
	-- ac_defeated.done() -- set_task で表示しない時に戻せるよう残す
	-- command, delay, duration, period, eachfight)
	task.set_task(task.PRIORITY_LOW,
		      task.new_task("ac defeated", 3, 3, 1, true))
    elseif mesg == 4 then -- 4 敵弱体??
	do end
    elseif mesg == 16 then-- 16 詠唱中断
        do end
    elseif mesg == 17 then -- 17 味方強化？
	do end
    elseif mesg == 206 then -- 強化切れ
	do end
    else
	do end
	--local msg = res.action_messages[mesg]["en"]
	--io_chat.notice("Action Message(0x029):", mesg, msg)
    end
end

-- Kill Message, when you gain XP/LP/CP/JP/MP
packet_handler[0x02D] = function(packet)
    --local player = windower.ffxi.get_player()
    --io_chat.print("============== packet(0x2D)")
    --if packet["Player Index"] == player.index then
    --    io_chat.print(packet)
    --end
end

-- Char Stats -- id がないので(パーティメンバーでなく)自分のみの情報？
packet_handler[0x061] = function(packet)
    -- 自分のユニティリーダー (エミネンス目標の自動設定で使う)
    ac_roe.on_unity_id(packet["Unity ID"])
    local player = windower.ffxi.get_player()
    local char = {
	main_job_id = packet["Main job"],
	sub_job_id = packet["Sub job"],
	unity_point = packet["Unity Points"],
	current_exp_point = packet["Current EXP"],
	next_exp_point = packet["Required EXP"],
	master_breaker = packet["Master Breaker"],
	synched_master_level = packet["Master Level"],
	current_exemplar_point = packet["Current Exemplar Points"],
	next_exemplar_point = packet["Required Exemplar Points"],
    }
    if char.master_breaker == nil then
	print("ERROR: char.master_breaker == nil at 0x061")
    end

    ac_char.update(player.id, char)
end

-- 自分のバフと、その失効時刻。バフが変わると届く。
-- windower.ffxi.get_player().buffs は ID しか持たないので、残り時間が
-- 要るコード (歌の掛け直し等) はここ経由で ac/buff を読む
local BUFF_EMPTY = 255  -- 空き枠

local function update_self_buffs(packet)
    local entries = {}
    for i = 1, 32 do
	local id = packet["Buffs "..i]
	local time = packet["Time "..i]
	if id ~= nil and id ~= BUFF_EMPTY and time ~= nil then
	    table.insert(entries, { id = id, time = time })
	end
    end
    ac_buff.update_self(entries)
end

-- This packet likely varies based on jobs, but currently I only have it worked out for Monstrosity.
packet_handler[0x063] = function(packet)
    local player = windower.ffxi.get_player()
    if player == nil then
	return
    end
    -- Order で中身が変わる。9 はバフ、それ以外 (2) がメリポ等
    if packet["Order"] == 9 then
	update_self_buffs(packet)
	return
    end
    local char = {
	current_merit_point = packet["Merit Points"],
	limit_breaker = packet["Limit Breaker"],
	max_merit_point = packet["Max Merit Points"],
    }
    ac_char.update(player.id, char)
end

-- Pet Info
packet_handler[0x067] = function(packet)
    --io_chat.printf("0x067 Pet Info MessageType:%d OwnerIndex:%d",
    -- packet["Message Type"], packet["Owner Index"])
end

-- メンバーのバフ ID を組み立てる。Buffs (32バイト) が下位 8bit、
-- Bit Mask (8バイト) が 1 バフあたり 2bit で上位を持つ。
-- 残り時間は入っていないので、分かるのは有無だけ。
-- ビットの並び順は実機で未検証。job/BRD.lua の USE_MEMBER_LACK 参照
local function decode_member_buffs(mask, low)
    local ids = {}
    if type(mask) ~= "string" or type(low) ~= "string" then
	return ids
    end
    for n = 1, 32 do
	local b = low:byte(n)
	local m = mask:byte(math.floor((n - 1) / 4) + 1)
	if b == nil or m == nil then
	    break
	end
	-- Lua 5.1 なのでビット演算子は使わない
	local high = math.floor(m / (4 ^ ((n - 1) % 4))) % 4
	local id = b + high * 256
	if id ~= BUFF_EMPTY then
	    table.insert(ids, id)
	end
    end
    return ids
end

-- Party status icon update
packet_handler[0x076] = function(packet)
    local now = os.time()
    for i = 1, 5 do
	local id = packet["ID "..i]
	local index = packet["Index "..i]
	-- 不在のメンバーは 0 で埋められている。
	-- index を必ず入れる。count_member が info.index を数値として見るので、
	-- ここで index 無しのエントリを作ると落ちる
	if type(id) == "number" and id > 0 and type(index) == "number" then
	    ac_party.update_party_member_info(id, {
		index = index,
		buffs = decode_member_buffs(packet["Bit Mask "..i],
					    packet["Buffs "..i]),
		buffs_at = now,
	    })
	end
    end
end

-- Alliance status update
packet_handler[0x0C8] = function(packet)
    local alliance_table = {}
    for i =1, 18 do
	local id = packet["ID "..i]
	local index = packet["Index "..i]
	local flags = packet["Flags "..i]
	local zone = packet["Zone "..i]
	alliance_table[id] = { id=id, index=index, flags=flags, zone=zone }
    end
    acinspect.party_update(alliance_table)
end

-- Party member update  (0x00D と似てる)
packet_handler[0x0DD] = function(packet)
    local id = packet["ID"]
    local info = {
	index = packet["Index"],
	main_job = packet["Main job"],
	main_job_level = packet["Main job level"],
	sub_job = packet["Sub job"],
	sub_job_level = packet["Sub job level"],
	master_level = packet["Master Level"],
	name = packet["Name"],
    }
    ac_party.update_party_member_info(id, info)
end

-- Char Update
packet_handler[0x0DF] = function(packet)
    local char = {
	main_job_id = packet["Main job"],
	sub_job_id = packet["Sub job"],
	-- master_level = packet["Master Level"],
	master_breaker = packet["Master Breaker"],
    }
    if char.master_breaker == nil then
	print("ERROR: char.master_breaker == nil at 0x0DF")
    end
    -- ac_char.update(id, char)
end

-- Update Current Sparks via 110
packet_handler[0x110] = function(packet)
    -- 今週のユニティ共通目標の組 (エミネンス目標の自動設定で使う)
    ac_roe.on_shared_designator(packet["Unity (Shared) designator"])
    local player = windower.ffxi.get_player()
    if player == nil then
	print("packet_handler[0x110]: player == nil")
	return
    end
    local char = {
	eminence_point = packet["Sparks Total"]
    }
    ac_char.update(player.id, char)
end

-- Currency Info (Currencies I)
packet_handler[0x113] = function(packet)
    local player = windower.ffxi.get_player()
    local char = {
	eminence_point  = packet["Sparks of Eminence"],  -- 70
	login_point     = packet["Login Points"],        -- A8
	resistane_point = packet["Resistance Credits"],  -- AC
	dominion_point  = packet["Dominion Notes"],      -- B0
	unity_point     = packet["Unity Accolades"],     -- E0
	--
	fire_crystals    = packet["Fire Crystals"],      -- E8
	ice_crystals     = packet["Ice Crystals"],       -- EA
	wind_crystals    = packet["Wind Crystals"],      -- EC
	earth_crystals   = packet["Earth Crystals"],     -- EE
	thunder_crystals = packet["Lightning Crystals"], -- E0
	water_crystals   = packet["Water Crystals"],     -- F2
	light_crystals   = packet["Light Crystals"],     -- F4
	dark_crystals    = packet["Dark Crystals"],      -- F6
	--
	deeds_point     = packet["Deeds"],               -- F6
    }
    ac_char.update(player.id, char)
    acevent.fire("char update", char)
end

-- Currency Info (Currencies2)
packet_handler[0x118] = function(packet)
    local player = windower.ffxi.get_player()
    local char = {
	hallmark       = packet["Hallmarks"],
	total_hallmark = packet["Total Hallmarks"],
	gallantry      = packet["Badges of Gallantry"],
	domain_point   = packet["Domain Points"],
	mog_segments   = packet["Mog Segments"],
	gallimaufry    = packet["Gallimaufry"],
    }
    ac_char.update(player.id, char)
    acevent.fire("char update", char)
end

-- エミネンス・レコードの今の目標。ビットで詰まっているので生データを読む
packet_handler[0x111] = function(packet, data)
    ac_roe.on_active_packet(data)
end

-- エミネンス・レコードの達成済みの目標
packet_handler[0x112] = function(packet, data)
    ac_roe.on_log_packet(data)
end

-- 計装: range の装備変更の結果 (outgoing/chunk.lua の equiplog と対)
local function log_equip_range_result(data)
    if data:byte(6) ~= 2 then
	return
    end
    local items = windower.ffxi.get_items()
    local eq = items and items.equipment or {}
    local same = eq.range == data:byte(5) and eq.range_bag == data:byte(7)
    io_chat.printf("equiplog: in 0x050 index=%d slot=%d bag=%d (windower: range=%s bag=%s)%s",
		   data:byte(5), data:byte(6), data:byte(7),
		   tostring(eq.range), tostring(eq.range_bag),
		   same and "" or " ずれている")
end

function M.incoming_handler(id, data, modified, injected, blocked)
    if id == 0x050 then
	log_equip_range_result(data)
    end
    local handler = packet_handler[id]
    --print("incoming_handler:",id)
    local done = false
    if handler ~= nil then
	local packet = packets.parse('incoming', data)
	handler(packet, data)  -- 生データが要るもの (0x111 など) の為に data も渡す
	done = true
    end
    if not done then  -- デバッグ用
	-- io_chat.print("incoming_handler id:".. string.format("0x%03X", id))
    end
end

return M
