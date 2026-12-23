_addon.author = 'Yoya'
_addon.version = '1.3.0'
_addon.commands = {'accountcluster', 'ac'}

local M = {}
-- このファイルの中だけで使う関数。定義 (function 名前) より前で使う所が
-- あるので、先に local で宣言しておく (グローバルにしない)
local argument_means_on, drop_junk_items_in_inventory, tick, tick_serial
__AC = M

require('functions')
local res_name = require 'res_name'
local control = require 'control'
local packets = require 'packets'

local utils = require 'utils'
local command = require 'command'
local task = require 'task'
local runner = require 'runner'
local role = require 'role'
local works = require 'works'
local contents = require 'contents'
contents.AC = M
local pull = require 'pull'
local io_chat = require 'io/chat'
local acevent = require 'event'

local use_silt = false
local use_beads = false
local use_faith = false

local item_data = require 'item/data'

local crystal_ids = item_data.crystal_ids -- クリスタル/塊
local seal_ids = item_data.seal_ids -- 印章
local cipher_ids = item_data.cipher_ids --  盟スクロール
local bayld_swap_ids = item_data.bayld_swap_ids --  ベヤルド交換品


-- https://docs.windower.net/commands/input/
-- 操作 (ウィンドウ切り替え系の bind は WC アドオンが持つ)
command.send('bind ^d ac party start') -- alt-d
command.send('bind !d ac party stop')  -- ctl-d
command.send('bind @d ac stop')        -- win-d
command.send('bind ^f ac show mob')

local keyboard = require 'keyboard'
local push_keys = keyboard.push_keys
local longpush_key = keyboard.longpush_key

local ac_pos = require 'ac/pos'
local ac_move = require 'ac/move'
ac_move.AC = M
local ac_record = require 'ac/record'
local ac_buff = require 'ac/buff'
local ac_char = require 'ac/char'

local turn_to_front = ac_move.turn_to_front

local ac_party = require 'ac/party'
local iam_leader = ac_party.iam_leader

local io_net = require 'io/net'

local io_ipc = require 'io/ipc'
io_ipc.AC = M  -- for callback

local acinspect = require 'inspect'

local acitem = require 'item'

local ws = require 'ws'
local acprob = require 'prob'
local aczone = require 'zone'
aczone.AC = M  -- for callback
local zone_change = require 'zone/change'
local zonein = require 'zone/zonein'
local outgoing_chunk = require 'outgoing/chunk'
local incoming_chunk = require 'incoming/chunk'
local incoming_text = require 'incoming/text'

local acmob = require 'mob'
local get_mob_position = acmob.get_mob_position

local acjob = require 'job'
__AC.job = acjob

local battle = require('battle')
local role_Sorcerer = require('role/Sorcerer')
local role_Leader = require('role/Leader')
local role_Follower = require('role/Follower')
local ac_defeated = require 'ac/defeated'
local ac_equip = require 'ac/equip'
local pstatus = require 'player_status'

local JunkItemIdSet = acitem.junk.JunkItemIdSet  -- 売却+廃棄 (かばんに集める用)
local SellItemIdSet = acitem.junk.SellItemIdSet
local DropItemIdSet = acitem.junk.DropItemIdSet

local trade_items_loop = function(mob, items, wait, enterWaits)
    for i, id in pairs(items) do
	if acitem.check_inventory_freespace() == false then
	    break
	end
	if acitem.bags_has_item(id) then
	    acitem.bags_to_inventory(id)
	    runner.wait(1)
	end
    end
    io_chat.print("↓ トレード開始 ↓")
    for i, id in pairs(items) do
	if not control.auto then
	    break
	end
	if acitem.inventory_has_item(id) then
	    acitem.trade_by_item_id(mob, id)
	    print("trade item:"..id)
	    runner.wait(1)
	    io_net.target_by_mob(mob)
	    if (wait-2) > 0 then
		runner.wait(wait-2)
	    end
	    runner.wait(1) -- targetからenter まで 1secの間を保証
	    for _, w in ipairs(enterWaits) do
		push_keys({"enter"})
		print("push enter > coroutine.sleep:"..w)
		runner.wait(1)
		io_net.target_by_mob(mob)
		runner.wait(w-1)
	    end
	end
    end
    io_chat.print("↑ トレード終了 ↑")
    control.auto = false
    runner.wait(1)
end

-- NPC (tname) に items を順にトレードする。NPC が居れば、レーンの中断不可
-- ジョブとして起動して戻る。走っている間 tick は体を動かす処理をしない
-- (runner.exclusive)。終わったら auto を下ろす
local idle_function_trade_items = function(tname, items, wait, enterWaits)
    local mob = windower.ffxi.get_mob_by_name(tname)
    if mob == nil or mob.name ~= tname then
        return
    end
    runner.start("trade", function()
	trade_items_loop(mob, items, wait, enterWaits)
    end, {
	interruptible = false,
	-- 中断・エラーでも、ループの末尾と同じく auto を下ろす
	on_end = function()
	    control.auto = false
	end,
    })
end

-- 金庫まで扱えるモーグリか (モグガーデン)
local can_use_safes = function(mob)
    return mob.name == "Green Thumb Moogle"
end

-- ジャンクアイテムをかばんに集める
local aggregate_junk_items_to_inventory = function(mob)
    local count = 0
    if can_use_safes(mob) then
	count = count + acitem.safes_to_inventory_by_set(JunkItemIdSet)
	print("aggregate_junk_items_to_inventory(safes): "..count)
    end
    count = count + acitem.bags_to_inventory_by_set(JunkItemIdSet)
    print("aggregate_junk_items_to_inventory(bags): "..count)
    return count
end

-- 処理すべきジャンクアイテムがどこにいくつ残っているか。
-- 売却/廃棄/移動のどれも成否を確認できない (パケット注入と非同期要求) ので、
-- 進捗はこの残数が減ったかどうかで判断する。
local count_junk_items_remaining = function(mob)
    local places = { "inventory", "bags" }
    if can_use_safes(mob) then
	table.insert(places, "safes")
    end
    return acitem.count_items_by_set(JunkItemIdSet, places)
end

local sell_junk_items_in_inventory = function()
    local total_count = acitem.count_items_by_set(SellItemIdSet, {"inventory"})
    io_chat.info(total_count.."回売却 start")
    local remain_count = total_count
    for index = 1, 80 do
        local item = windower.ffxi.get_items(0, index)
	-- io_chat.print({ "item:", item.status, item.id, res.items[item.id].ja })
        if item and SellItemIdSet[item.id] == true then
            -- 0x084 売却価格の問い合わせ, 0x085 売却確定
            packets.inject(packets.new('outgoing', 0x084, {
                ['Count'] = item.count,
                ['Item'] = item.id,
                ['Inventory Index'] = index,
            }))
            packets.inject(packets.new('outgoing', 0x085, {}))
	    if control.debug then
		io_chat.print({"item:", res_name.item_ja(item.id), item.id, item.status})
	    end
            remain_count = remain_count - 1
            if remain_count <= 0 then
                break
            end
            if remain_count % 5 == 0 then
                io_chat.info("# "..remain_count.."/"..total_count)
            end
            -- runner.wait(math.random(6,8)/4)  -- 店売りUIガード動く
	    runner.wait(math.random(7,8)/4)
        end
    end
    print("junk sold out", total_count)
    io_chat.info(total_count.."回売却 end")
---  stop() ---何故か動かない
    return total_count
end

-- かばんの空きより多いジャンクを捌くには何周も要る。多めに取る。
local SELL_MAX_ROUND = 80

local sell_junk_items_loop = function(mob)
    print("Aggregate Bag Junk Items to Inventory")
    local prev_remain = math.huge
    local round = 0
    while control.auto do
	round = round + 1
	-- 「集める → 売る → 捨てる」の順。集めた分をその周で処理しないと
	-- 残数が減らず、進捗なしと誤判定する。
	io_chat.print("かばんに集める")
	aggregate_junk_items_to_inventory(mob)
	sell_junk_items_in_inventory()
	drop_junk_items_in_inventory()
	-- sleep しないと落ちる事がある。最後に売った分がかばんから消えるのを
	-- 待つ意味もあるので、残数を数える前に入れる。
	runner.wait(2)
	local remain = count_junk_items_remaining(mob)
	if remain == 0 then
	    break
	end
	if remain >= prev_remain then
	    -- 売却も廃棄も移動も通っていない。回り続けても無駄。
	    io_chat.warnf("売却が進まないので中断します (残 %d 件)", remain)
	    break
	end
	if round >= SELL_MAX_ROUND then
	    io_chat.warnf("売却を %d 周しても終わりません (残 %d 件)",
			  SELL_MAX_ROUND, remain)
	    break
	end
	prev_remain = remain
    end
    control.auto = false
    runner.wait(1)
    io_chat.notice("all売却 end")
end

-- ジャンクの集約・売却・廃棄を、レーンの中断不可ジョブとして起動して戻る。
-- 数分かかるので tick の中で回さない。走っている間 tick は体を動かす処理を
-- しない (runner.exclusive)。起動できたら true。既に走っている時や、
-- 自動移動などがレーンを使っている時は起動せず false (次の tick で呼び直す)
local idle_function_sell_junk_items = function(mob)
    return runner.start("sell", function()
	-- ループは control.auto の間だけ回る。西アドゥリンの zone tick は
	-- auto off のまま呼ぶので、ここで立てる
	control.auto = true
	sell_junk_items_loop(mob)
    end, {
	interruptible = false,
	-- 中断・エラーでも、終わったら auto を下ろす (ループの末尾と同じ)
	on_end = function()
	    control.auto = false
	end,
    })
end
M.idle_function_sell_junk_items = idle_function_sell_junk_items

function drop_junk_items_in_inventory()
    local count = 0
    for index = 1, 80 do
        local item = windower.ffxi.get_items(0, index)
        if item and DropItemIdSet[item.id] == true then
            count = count + 1
	    windower.ffxi.drop_item(index, item.count)
	    runner.wait(math.random(6,8)/5)
        end
    end
    if count > 0 then
	io_chat.noticef("廃棄 %d 件 完了", count)
    end
    return count
end



local idle_function_west_adoulin = function()
    local mob = windower.ffxi.get_mob_by_target("t")
    if mob == nil then
        return
    end
    if mob.name == "Defliaa" then
        idle_function_sell_junk_items(mob)
    elseif mob.name == "Eternal Flame" then
        if acitem.inventory_freespace_num() > 0 then
            command.send('sparks buyall Acheron Shield')
            control.auto = false
        end
        control.auto = false
    elseif mob.name == "Nunaarl Bthtrogg" then
        local n = acitem.inventory_freespace_num()
        io_chat.info("かばんの空きは"..n.."*99 = "..(n*99))
        control.auto = false
    end
end

local idle_function_east_adoulin = function(mob) -- 東アドゥリン
    if mob == nil then return end
    if mob.name == "Malgrom" then
	idle_function_sell_junk_items(mob)
    end
    idle_function_trade_items("Runje Desaali", bayld_swap_ids, 5, {})
--  idle_function_trade_items("Winrix", gob_dial_key_ids, 5, {})
end

local idle_function = function()
    -- print("idle_function")
    if  use_silt then
        windower.ffxi.run(false)
        use_silt = acitem.use_item_include_bags(6391)
        return
    end
    if  use_beads then
        windower.ffxi.run(false)
        use_beads = acitem.use_item_include_bags(6392, 4)
        return 
    end
    if  use_faith then -- フェイス手引書
        windower.ffxi.run(false)
        use_faith = acitem.use_item_include_bags(6716, 4)
        return
    end
    if use_silt or use_beads or use_faith then
        return
    end
    local zone = windower.ffxi.get_info().zone
    local mob = windower.ffxi.get_mob_by_target("t")
    if mob == nil then
        return
    end
    if zone == 50 then --- 西アトルガン
	-- 適当なので要改善
	idle_function_trade_items("Tateeya", acitem.automaton.attachment_ids, 4, {15,4,4})
    elseif zone == 246 then --- ジュノ港
	idle_function_trade_items("Shemo", seal_ids, 3, {2,4})  --- or Shami
    elseif zone == 230 then -- 南サンドリア
	idle_function_trade_items("Gondebaud", cipher_ids, 4, {15,2})
	-- 盟-マルグレートで失敗するので、以下の調整をしてみたがダメだった
	-- idle_function_trade_items("Gondebaud", cipher_ids, 7, {14,14})
    elseif zone == 232 then -- サンドリア港
	idle_function_trade_items("Joulet", {4401,5789}, 5, {}) -- 堀ブナ
    elseif zone == 256 then -- 西アドゥリン
        idle_function_west_adoulin()
    elseif zone == 257 then -- 東アドゥリン
	idle_function_east_adoulin(mob)
    end
    -- ワークス応援
    -- ワークスはメニュー操作で長く待つので、レーンの中断不可ジョブにして
    -- 戻る。中断されたら各モジュールの auto を下ろす (works.stop と同じ)
    if mob.name == "Station Worker" then
	runner.start("works boost", function()
	    works.boost.station_worker_function(zone, mob)
	end, {interruptible = false,
	      on_end = function() works.boost.auto = false end})
	control.auto = false
    end
    if mob.name == "Ergon Locus" then
	runner.start("works survey", function()
	    works.survey.ergon_locus_function()
	end, {interruptible = false,
	      on_end = function() works.survey.auto = false end})
    end
    contents.npc_action_handler(zone, mob)
    aczone.npc_action_handler(zone, mob)
end


-- tick の各部分がどれだけ止めているかの計測 (ac tick stat)。
-- sleep をレーンへ移す順番を決めるため。TODO.md「sleep とガード」段階 2
-- name => { n=回数, sum=合計秒, max=最大秒, over=1 秒を超えた回数 }
local tick_stat = {}
local tick_stat_since = os.clock()
local last_tick_start = nil
-- tick の中で呼ばれた runner.wait。呼び出し元 => { n=回数, sum=合計秒 }
local tick_wait_stat = {}
local tick_co = nil

-- runner.wait から呼ばれる。tick の coroutine の wait だけを、呼び出し元
-- 3 段 (wait を呼んだ所 < その呼び出し元 < ...) ごとに数える
local function tick_wait_observer(sec)
    if coroutine.running() ~= tick_co then
	return
    end
    local where = {}
    for level = 3, 5 do  -- 1: この関数, 2: runner.wait
	local info = debug.getinfo(level, "Sl")
	if info == nil then
	    break
	end
	table.insert(where, info.short_src..":"..tostring(info.currentline))
    end
    local key = table.concat(where, " < ")
    local st = tick_wait_stat[key]
    if st == nil then
	st = { n=0, sum=0 }
	tick_wait_stat[key] = st
    end
    st.n = st.n + 1
    st.sum = st.sum + sec
end

local function tick_stat_add(name, sec)
    local st = tick_stat[name]
    if st == nil then
	st = { n=0, sum=0, max=0, over=0 }
	tick_stat[name] = st
    end
    st.n = st.n + 1
    st.sum = st.sum + sec
    if sec > st.max then
	st.max = sec
    end
    if sec > 1 then
	st.over = st.over + 1
    end
end

local function timed(name, fn, ...)
    local c0 = os.clock()
    local r = fn(...)
    tick_stat_add(name, os.clock() - c0)
    return r
end

local function tick_stat_show()
    local names = {}
    for name, _ in pairs(tick_stat) do
	table.insert(names, name)
    end
    table.sort(names, function(a, b) return tick_stat[a].sum > tick_stat[b].sum end)
    io_chat.infof("tick stat: %.0f 秒間 (period=%.1f)", os.clock() - tick_stat_since,
		  control.period)
    for _, name in ipairs(names) do
	local st = tick_stat[name]
	io_chat.printf("  %-14s n=%5d sum=%7.1f max=%5.2f avg=%5.2f >1s=%d",
		       name, st.n, st.sum, st.max, st.sum / st.n, st.over)
    end
    local keys = {}
    for key, _ in pairs(tick_wait_stat) do
	table.insert(keys, key)
    end
    table.sort(keys, function(a, b) return tick_wait_stat[a].sum > tick_wait_stat[b].sum end)
    io_chat.info("tick 内の runner.wait (多い順に 10 件)")
    for i = 1, math.min(10, #keys) do
	local st = tick_wait_stat[keys[i]]
	io_chat.printf("  n=%4d sum=%6.1f %s", st.n, st.sum, keys[i])
    end
end

local function tick_stat_reset()
    tick_stat = {}
    tick_wait_stat = {}
    tick_stat_since = os.clock()
    last_tick_start = nil
end

-- tick が control.period より長くかかっても、次の tick までに空ける秒。
-- 送ったキーやターゲットの変更が反映される前に、古い状態で動かないため
local TICK_MIN_WAIT_SEC = 0.1

function tick()
    local c0 = os.clock()
    if last_tick_start ~= nil then
	-- tick の開始から次の開始まで。理想は control.period
	tick_stat_add("(interval)", c0 - last_tick_start)
    end
    last_tick_start = c0
    tick_co = coroutine.running()
    runner.set_wait_observer(tick_wait_observer)
    tick_serial()
    -- tick_serial はどこでも return するので、走行の後始末はここでやる。
    -- 「誰も走りたいと言わなかった tick なら止める」
    timed("apply_run", ac_move.apply_run)
    tick_stat_add("(tick)", os.clock() - c0)
    -- tick の間だけ見張る。load のループが tick の後に寝る分は数えない
    runner.set_wait_observer(nil)
end

-- 発動後に /item を打って装備を戻すまでの余裕
local WARP_WAIT_MARGIN_SEC = 15
local warp_waiting = ac_equip.warp_waiting  -- 指輪の付け替えも見る (ac/equip.lua)

function tick_serial()
    -- print("tick_serial")
    local player = windower.ffxi.get_player()
    local me = windower.ffxi.get_mob_by_target("me")
    if player == nil or me == nil then
	-- ログイン時に player は nil
	-- エリアチェンジ時に me ターゲットできない
	return
    end
    timed("warp_handler", zone_change.warp_handler_tick)
    role_Follower.tick_trail(me)  -- フォロワーがたどる、リーダーの足跡
    -- 売却などの UI 操作がレーンで走っている間は、体を動かす処理をしない。
    -- 以前はそれらが tick の中で回り、tick ごと止まっていたのと同じ状態。
    -- warp_handler_tick は座標の跳びを追い続ける必要があるので、この手前
    if runner.exclusive() then
	return
    end
    timed("zone", aczone.tick, player)
    timed("contents", contents.tick, player)
    timed("task", task.tick)
    io_ipc.publish_job()  -- 自分のジョブを他のキャラに知らせる (60 秒ごと)
    -- 読み込み中に走ったり装備・魔法を出すと、背景が出ないまま操作不能に
    -- なり、POL ごと落ちる事がある。warp_handler_tick は座標の跳びを
    -- 追い続ける必要があるので、この手前までは回す
    if zonein.is_loading() then
        return
    end
    -- ワープの待ち中は反撃で交戦しない。交戦すると ac_equip.tick が装備を
    -- 戻して、付けたデジョンリングが外れる (Opasan 12-13 のログ)
    if not control.auto then
        -- 移動中 (ac move) は、PT が戦っている敵にも加わる
        local fight_tick = battle.reactive_tick
        if ac_move.auto and control.reactive then
            fight_tick = battle.move_fight_tick
        end
        if not warp_waiting() and
            timed("reactive", fight_tick, player, ac_move.battle_paused) then
            -- 反撃で交戦したら auto に切り替え、WS/JA/MA やフォロワーの参戦は
            -- auto の仕組みに任せる。attack は off にして、倒した後に別の敵を
            -- 探しに行かないようにする (ac attack off 相当)。
            -- start は呼ばない。base_pos は明示的に start した場所のままにする
            control.auto = true
            control.attack = false
            io_chat.info("反撃のため auto on, attack mode off")
        end
        return
    end
    --
    -- ここからは control.auto のみ
    --
    if not warp_waiting() then
        timed("equip", ac_equip.tick, player)
    end
    timed("job", acjob.tick, player)
    -- リーダーだけが送る。フォロワーはこれで参戦する敵を知る
    timed("publish_enemy", io_ipc.publish_enemy)
    -- クリスタルはカバンに仕舞う
    if acitem.check_bags_freespace() then
        for i, id in pairs(crystal_ids) do
            if acitem.inventory_has_item(id) then
                acitem.move_to_bags(id)
            end
        end
    end
    -- 待機、マウント(85)
    -- https://github.com/Windower/Resources/blob/master/resources_data/statuses.lua
    if player.status == pstatus.IDLE or player.status == pstatus.MOUNTED then
	--- 待機中
	timed("idle_function", idle_function)
	if ac_move.auto then  -- automove 中
	    pull.base_pos = {x=0, y=0, z=0}
	    get_mob_position(pull.base_pos, "me")  -- start pos を更新
	    -- 絡まれたら (殴られたら) その敵と交戦する。交戦すると ac/move の
	    -- wait_battle_over が走るのを止め、交戦が終わって次に絡まれて
	    -- いなければ移動を再開する。マウント中は戦えないので除く
	    -- PT の誰かが戦っている敵 (claim が PT) にも、届く距離なら加わる
	    if player.status == pstatus.IDLE and not warp_waiting() then
		timed("move_fight", battle.move_fight_tick, player, ac_move.battle_paused)
	    end
	elseif warp_waiting() then
	    -- ワープの待ち中は新しい敵を探して戦わない
	else -- automove 中は敵を探索して戦ったり、所定の位置に戻ったりしない
	    if iam_leader() == true or control.puller then
		timed("leader_idle", role_Leader.tick_idle, player, me)
	    elseif iam_leader() == false then
		timed("follower_idle", role_Follower.tick_idle, player, me)
	    end
	end
    elseif player.status == pstatus.ENGAGED then  -- 戦闘中
	-- ワープの待ち中は WS や敵への接近をしない (詠唱や移動で /item が
	-- 失敗する)。回復などジョブの tick は上で回っている
	if not warp_waiting() then
	    timed("battle", battle.tick, player, me)
	end
    elseif player.status == pstatus.DEAD then  -- 死亡
    elseif player.status == pstatus.EVENT then  -- イベント中
    elseif player.status == pstatus.RESTING then  -- 休憩中
    else
	print("player.status: "..player.status)
    end
end

local start = function()
    control.attack = true
    pull.base_pos = {x=0,y=0,z=0}
    get_mob_position(pull.base_pos, "me")
    control.auto = true
    io_chat.noticef('<<<<<<< AC START >>>>>>> {x=%d y=%d z=%d}',
		    math.round(pull.base_pos.x,2), math.round(pull.base_pos.y,2),
		    math.round(pull.base_pos.z,2))
    ac_defeated.done()
    io_chat.infof("attack=%s enemy_range=%d, enemy_filter=%s ", tostring(control.attack), control.enemy_range, tostring(control.enemy_filter))
    io_chat.infof("puller=%s wstp=%d provoke=%d, calm=%s", tostring(control.puller), control.wstp, control.provoke, tostring(control.calm))
end
M.start = start

local stop = function()
    io_chat.notice('>>>>>>> AC STOP <<<<<<<')
    control.auto = false
    ac_move.stop()
    runner.cancel(true)  -- 移動以外でレーンに残っているものも止める
    works.stop()
    task.all_clear()
    runner.wait(1)
    windower.ffxi.run(false)
    -- command.send('sparks fail')  -- exit_sparks
end
M.stop = stop

local start_party = function()
    -- 自分の start() が先。io_ipc.send_party は人数分 sleep するので、後ろに
    -- 置くと待っている間 base_pos が古いままで、古い場所へ走り出してしまう
    start()
    if iam_leader() then
	io_chat.notice('<<<<<<< AC START Party >>>>>>>')
	io_ipc.send_party("start")
    end
end

local stop_party = function()
    if iam_leader() then
	io_chat.notice('>>>>>>> AC STOP Party <<<<<<<')
	io_ipc.send_party("stop")
    end
    stop()
end

windower.register_event('ipc message', function(message)
    if control.debug then
	print("AC: ipc message:", message)
    end
    io_ipc.receive(message)
end)


local change_ws = function(wskey)
    if wskey == nil then
        io_chat.print(ws.get_weapon_skill_usage())
        return
    end
    if wskey == 'any' then
        wskey = ws.get_any_weapon_skill()
    elseif wskey == 'stop' or wskey == 'no' then
        ws.weaponskill = nil
        io_chat.print("ws stop")
        return
     end
    print('wskey', wskey)
    if ws.weaponskill_table[wskey] == nil then
        print("unknown ws", wskey)
        return
    end
    ws.weaponskill = wskey
    local ws_name = ws.weaponskill_table[ws.weaponskill]
    io_chat.print('set any', wskey, '=>', ws_name)
end

local show_mob = function()
    print("show_mob")
    local mob = windower.ffxi.get_mob_by_target("t")
    if mob == nil then
---        print("not found mob by target:" ..target)
    else
        io_chat.print(mob)
    end
    local me_pos = {}
    if get_mob_position(me_pos, "me") == true then
	io_chat.print("utils.distance: ", ac_pos.distance(me_pos, mob))
    end
end

function argument_means_on(s)
    if utils.table.contains({"on", "yes", "y", "enable", "1"}, s) then
	return true
    end
    if utils.table.contains({"off", "of", "no", "n", "disable", "0"}, s) then
	return false
    end
    return nil
end

-- ac warp / dim / holla / mea
local WARP_SUBCOMMANDS = { warp = true, dim = true, holla = true, mea = true }

-- 同じ PC の複数キャラが同時にゾーンインすると、背景が出ないまま固まって
-- POL ごと落ちる事がある。発動をこの秒数ずつずらす
local WARP_STAGGER_SEC = 2

-- stagger_on が真の時だけ発動をずらす (ac all warp)。直に叩いた時は delay 秒
function M.warp_with_equip(arg, delay, stagger_on)
    task.all_clear()
    local player = windower.ffxi.get_player()
    -- 何番目に飛ぶか。フォロワーを名前順に並べ、リーダーは最後。
    -- 戦闘中に先にリーダーが抜けると、回復フェイスもいなくなり、残った
    -- フォロワーが死ぬ。どのキャラでも同じ順になるよう、自分のスロット
    -- 位置 (p0 は常に自分) ではなく名前で決める。フェイスは数えない
    local am_leader = iam_leader() -- ac_party.leader_id もここで更新される
    local party = windower.ffxi.get_party()
    local followers = {}
    for i = 0, 5 do
	local member = party["p"..i]
	if member ~= nil and member.name ~= nil and
	    not (member.mob ~= nil and member.mob.is_npc) and
	    not (member.mob ~= nil and member.mob.id == ac_party.leader_id) then
	    table.insert(followers, member.name)
	end
    end
    table.sort(followers)
    local order = #followers -- リーダー
    if not am_leader then
	for i, name in ipairs(followers) do
	    if name == player.name then
		order = i - 1
	    end
	end
    end
    local stagger = stagger_on and order * WARP_STAGGER_SEC or 0
    -- 待っている間、tick は反撃・装備の戻し・敵探しをしない (warp_waiting)。
    -- 中断されても残らないよう、期限で切れる印にする
    control.warp_until = os.clock() + delay + stagger + WARP_WAIT_MARGIN_SEC
    if arg == 'warp' then
	if player.main_job == "BLM" or player.sub_job == "BLM" and
	    100 <= player.vitals.mp then
	    io_chat.print("### 魔法ワープ", arg, stagger.."秒後")
	    task.set_task_simple('input /ma デジョン <me>', stagger, 5)
	    return
	end
    end
    io_chat.print("### 指輪ワープ", arg)
    if arg == 'warp' or
	arg == 'dim' or arg == 'holla' or arg == 'mea' then
	local item_name = "デジョンリング"
	local item_id = 28540
	if arg == "holla" then
	    item_name = "Ｄ．ホラリング"
	    item_id = 26176
	elseif arg == "dim" then
	    item_name = "Ｄ．デムリング"
	    item_id = 26177
	elseif arg == "mea" then
	    item_name = "Ｄ．メアリング"
	    item_id = 26178
	end
	task.all_clear()
	io_chat.info(item_name..(delay + stagger).."秒前")
	local slot_right_ring = 14
	acitem.use_equip_item(slot_right_ring, item_id, item_name,
			      delay + stagger)
    else
	print("Unknown arg:", arg)
    end
end

windower.register_event('addon command', function(...)
    local subcommand = select(1, ...)
    local arg1 = select(2, ...)
    local arg2 = select(3, ...)
    local arg3 = select(4, ...)
    local arg4 = select(5, ...)
    local arg5 = select(6, ...)
    M.addon_command_handler(subcommand, arg1, arg2, arg3, arg4, arg5)
end)

-- ac garden return/west/east: 話しかけて移動するまでの試行回数と、
-- メニューを選んでからゾーンが変わるのを待つ秒 (成功時は 10 秒前後)
local GARDEN_TRY_MAX = 3
local GARDEN_ZONE_WAIT_SEC = 30

-- ac garden <行き先>: モグガーデンのモーグリ/流木を操作する
local cmd_garden = function(zone, arg1)
    if zone ~= 280 then
	io_chat.warn("ガーデン以外にいます zone: "..zone)
	return
    end
    if arg1 == 'return' or arg1 == 'ret' or arg1 == 'r' or -- 元に戻る
	arg1 == 'west' or arg1 == 'w' or  -- 西アドゥリン
	arg1 == 'east' or arg1 == 'e' then  -- 東アドゥリン
	-- ac all g r で半分ほど失敗していた。ログでは 3 通り:
	-- タゲが外れていて応答が無い、応答の後のキー操作が別の項目に当たる、
	-- 応答の後に何も起きない。どれもガーデンに残るので、出られたかを
	-- ゾーンで確かめ、残っていたら会話を閉じて最初からやり直す
	local in_garden = function()
	    local info = windower.ffxi.get_info()
	    return info ~= nil and info.zone == 280
	end
	for try = 1, GARDEN_TRY_MAX do
	    if not in_garden() then
		return
	    end
	    if try > 1 then
		io_chat.warnf("モーグリに話しかけ直す (%d/%d)", try, GARDEN_TRY_MAX)
	    end
	    push_keys({"escape"})
	    -- レーンのジョブの中なので、移動はその場で走り切ってから戻る
	    -- (command.send で別に起動すると、このジョブが終わるまで待たされる)
	    ac_move.auto_move_to(zone, {"mog"}, aczone.get_route_table(zone))
	    runner.wait(3)
	    windower.ffxi.run(false)
	    if control.debug then  -- 計装: タゲが外れる原因を探す
		local p = windower.ffxi.get_player()
		local t = windower.ffxi.get_mob_by_target("t")
		io_chat.printf("garden: 話しかける前 <t>=%s lock=%s",
			       t and t.name or "なし",
			       p and tostring(p.target_locked) or "?")
	    end
	    local greeting = incoming_text.watch("どうしたクポ")
	    longpush_key("enter", 1.0)
	    -- 以前のログでは、5 秒を少し過ぎてから応答が出る事があった
	    if incoming_text.wait(greeting, 10) then
		runner.wait(0.5)  -- 表示からメニューが入力を受けるまでの余裕
		-- 別の場所に移動したい
		push_keys({"right", "right", "up", "enter"})
		runner.wait(0.5)
		if arg1 == 'return' or arg1 == 'ret' or arg1 == 'r' then
		    push_keys({"down", "enter"})          -- 元に戻る
		elseif arg1 == 'west' or arg1 == 'w' then
		    push_keys({"down", "down", "enter"})  -- 西アドゥリン
		elseif arg1 == 'east' or arg1 == 'e' then
		    push_keys({"right", "enter"})         -- 東アドゥリン
		end
		-- 移動が始まればゾーンが変わる。読み込みが遅くても足りるよう長めに
		if runner.wait_until(function() return not in_garden() end,
				     GARDEN_ZONE_WAIT_SEC) then
		    return
		end
		io_chat.warn("モーグリのメニューで移動できませんでした")
	    else
		local p = windower.ffxi.get_player()
		local t = windower.ffxi.get_mob_by_target("t")
		io_chat.warnf("モーグリの応答がありません status=%s <t>=%s 距離=%s",
			      p and tostring(p.status) or "?",
			      t and t.name or "なし",
			      t and string.format("%.1f", math.sqrt(t.distance)) or "-")
	    end
	    -- どの画面か分からないのでメニューは操作せず、閉じてからやり直す
	    for _ = 1, 5 do
		local p = windower.ffxi.get_player()
		if p == nil or p.status ~= pstatus.EVENT then
		    break
		end
		push_keys({"escape"})
		runner.wait(1)
	    end
	    runner.wait(1)
	end
	if in_garden() then
	    io_chat.errorf("ガーデンから出られませんでした (%d 回)", GARDEN_TRY_MAX)
	end
    elseif arg1 == 'flot' or arg1 == 'f' then
	local flotsam = windower.ffxi.get_mob_by_name("Flotsam")
	ac_move.run_to_mob(flotsam)
	push_keys({"escape"})
	runner.wait(1)
	io_net.target_by_mob(flotsam)
	runner.wait(2)
	utils.target_lockon(true)
	runner.wait(1)
	-- 念入りに
	windower.ffxi.run(false)
	io_net.target_by_mob(flotsam)
	utils.target_lockon(true)
	ac_move.run_to_mob(flotsam)
	--
	push_keys({"enter"})
	runner.wait(1)
	push_keys({"enter"})
    else
	io_chat.errorf("ac garden in|out|flot", zone)
    end
end

-- ac patrol <人数> <mailbox|garden|gob>: ログイン画面から順に各キャラを
-- 巡回し、宅配ボックス確認や栽培などを済ませてログアウトする
local cmd_patrol = function(zone, arg1, arg2)
	if zone ~= nil and zone ~= 0 then
	    io_chat.errorf("多分、ログイン画面じゃないです zone:%d", zone)
	    return
	end
	contents.set_type(contents.Idle)
	-- ログイン
	local n = tonumber(arg1, 10)
	if n == nil or
	    not utils.table.contains({"mailbox", "garden", "m", "mm", "g", "gob"}, arg2) then
	    print("ac patrol <chara number> { mailbox | garden(g) | m | mm | gob} ")
	else
	    for i = 1, n do
		print("Patrol #", i, "/", n)
		push_keys({"enter"})
		runner.wait(1)
		push_keys({"enter"})
		runner.wait(20)
		local zone2 = 0
		for i = 1, 3 do
		    zone2 = windower.ffxi.get_info().zone
		    if zone2 ~= 0 then
			break
		    end
		    -- おそらくログイン画面のまま
		    print("maybe, you are in login select")
		    runner.wait(3)
		end
		if zone2 == 0 then  -- おそらくログイン画面のまま
		    print("maybe, you are in login select !!!!!")
		    push_keys({"down"})
		    break
		end
		local me = windower.ffxi.get_mob_by_target("me")
		if not aczone.in_moghouse(zone2, me) then
		    print("多分、モグハウスじゃないです zone:", zone2)
		    command.send('input /logout')  -- 30秒かかる
		    runner.wait(30 + 1)
		    push_keys({"down"})
		    break
		end
		if arg2 == "mailbox" or arg2 == "m" or arg2 == "mm" then
		    command.send('input /mailbox')  -- 宅配ポストを開ける
		    runner.wait(4)
		    if arg2 == "mm" then
			for i = 1, 8 do
			    push_keys({"enter", "enter"})
			    runner.wait(0.5)
			    push_keys({"right"})
			    runner.wait(0.5)
			    if i == 4 then
				push_keys({"left", "left", "left", "down"})
				runner.wait(0.5)
			    end
			end
		    end
		    runner.wait(1)
		    ---
		    push_keys({"escape"})
		elseif arg2 == "garden" or arg2 == "g" then  -- 栽培
		    command.send('input /garden')  -- 宅配ポストを開ける
		    runner.wait(5)
		    push_keys({"enter"})  -- モグ金庫
		    runner.wait(2)
		    push_keys({"enter"})  -- 植木鉢
		    runner.wait(2)
		    push_keys({"enter"})  -- 様子を見る
		    runner.wait(1)
		    push_keys({"escape"})
		    runner.wait(1)
		    push_keys({"escape"})
		elseif arg2 == "gob" then  -- ゴブの不思議箱
		    windower.ffxi.turn(3.14/2)  -- ドアの方を向く
		    turn_to_front()
		    io_net.target_by_mob_name("Door:Back to Town")
		    runner.wait(1)
		    push_keys({"enter", "enter"})
		    runner.wait(1)
		    -- 出るエリアを選択するに合わせる
		    push_keys({"down", "down", "down", "enter"})
		    -- runner.wait(1)
		    push_keys({"down", "enter"})  -- 東アドゥリンを選択
		    runner.wait(8)
		    -- レーンのジョブの中なので、移動はその場で走り切ってから戻る
		    ac_move.auto_move_to(windower.ffxi.get_info().zone, {"gob"},
					 aczone.get_route_table(windower.ffxi.get_info().zone))
		    runner.wait(40)
		    print("after sleep 50")
		else
		    print("internal error: ac patrol <chara number> {mailbox|garden|gob} ")
		    break
		end
		runner.wait(2)
		command.send('input /logout')
		runner.wait(7)  -- 5 だとたまに間に合わない
		push_keys({"down"})
	    end
	    for i = 1, n do
		push_keys({"up"})
	    end
	end
end

-- ac use <silt|beads|faith|moolah|dec|insne|scroll|soulstonesack>:
-- アイテムの使用や学習をまとめて行う
local cmd_use = function(arg1)
	if arg1 == 'silt' then
	    use_silt = not use_silt
	    io_chat.info("item silt using start", use_silt)
	elseif arg1 == 'beads' then
	    use_beads = not use_beads
	    io_chat.info("item beads using start", use_beads)
	elseif arg1 == 'faith' then
	    use_faith = not use_faith
	    io_chat.info("item faith using start", use_faith)
	elseif arg1 == 'moolah' then
	    -- モグのおひねり
	    local slot_ammo = 3
	    local moolah_item_list = {
		{id=18469, name="モグのおいわい"},
		{id=19181, name="モグのおだちん"},
		{id=19246, name="モグのへそくり"},
		{id=19776, name="モグのおひねり"},
		{id=21369, name="モグのたなぼた"},
		{id=21370, name="ゴブのたなぼた"},
	    }
	    io_chat.notice("ac moolah # start")
	    acitem.use_equip_item_sequence(slot_ammo, moolah_item_list, 11)
	    io_chat.notice("ac moolah # end")
	elseif arg1 == 'dec' then
	    io_chat.print("【包】使用開始")
	    runner.wait(0.5)
	    for i,id in ipairs(item_data.dec_items) do
		local c = acitem.inventory_count_by_item_id(id)
		for _ = 1, c do
		    acitem.use_item_include_bags(id)
		    runner.wait(3)  -- 2 だと NG
		end
	    end
	    io_chat.print("【包】使用終わり")
	elseif arg1 == 'insne' then
	    io_chat.notice("アイテムでインス二開始")
	    local insne_items = {
		[4165] = "サイレントオイル",
		[4164] = "プリズムパウダー",
	    }
	    for item_id, item_name in pairs(insne_items) do
		if not acitem.inventory_has_item(item_id) then
		    local count = acitem.bags_to_inventory(item_id)
		    if count < 1 then
			io_chat.error("アイテムがバッグに見つかりません:"..item_name)
			return
		    else
			io_chat.info("アイテムをバックに移動:"..item_name)
		    end
		    runner.wait(1)
		end
	    end
	    for _, item_name in pairs(insne_items) do
		windower.ffxi.run(false)
		local c = 'input /item '..item_name..' <me>'
		command.send(c)
		runner.wait(3)
	    end
	elseif arg1 == 'scroll' then
	    io_chat.print("スクロール学習開始")
	    runner.wait(0.5)
	    for i,id in ipairs(item_data.magic_scrolls) do
		acitem.use_item_include_bags(id)
	    end
	    io_chat.print("スクロール学習終わり")
	elseif arg1 == 'soulstonesack' then
	    io_chat.notice("石の袋開き開始")
	    control.auto = true
	    while control.auto and
		acitem.inventory_has_item_in_set(item_data.soul_stone_sack_id_set) do
		for i,id in ipairs(item_data.soul_stone_sacks) do
		    if not acitem.check_bags_freespace() then
			io_chat.info("アイテム満杯")
			break
		    end
		    acitem.use_item_include_bags(id)
		end
	    end
	    io_chat.notice("石の袋開き終わり")
	else
	    io_chat.error("ac use { silt | beads | moolah | dec | scroll | soulstonesack}")
	end
end

-- ac timer <秒>: 残り時間をカウントダウン表示する
local cmd_timer = function(arg1)
    local start_time = os.time()
    local period = tonumber(arg1, 10)
    if period == nil then
	io_chat.error("ac timer <period>", arg1)
	return
    end
    io_chat.info("<<< timer start >>>", period)
    while (os.time() - start_time) <= period do
	local remain = period - (os.time() - start_time)
	local th
	if remain < 5 then -- 毎秒
	    th = remain
	elseif remain < 30 then -- 5秒毎
	    th = remain - remain % 5
	elseif remain < 60 then -- 10秒毎
	    th = remain - remain % 10
	else -- 30秒分ごと
	    th = remain - remain % 30
	end
	if th == remain then
	    io_chat.printf("=== Timer 残り %d/%d ===", remain, period)
	end
	runner.wait(1)
    end
    io_chat.info(">>> Time End <<<", period)
end

-- 実行レーンの様子を見る。probe は実機での確認用 (TODO.md「sleep とガード」段階 1)
local cmd_runner = function(arg1, arg2)
    if arg1 == 'probe' then
	runner.start("probe", function()
	    -- runner.wait が実時間でどれだけ待つか。os.clock が壁時計かも見る
	    local c0, t0 = os.clock(), os.time()
	    runner.wait(3)
	    io_chat.infof("runner probe: wait(3) -> os.clock %.2f秒 os.time %d秒",
			  os.clock() - c0, os.time() - t0)
	    -- 移行済みの関数 (中で runner.wait する) をレーンから呼べるか
	    io_chat.info("runner probe: keyboard.push_keys({0.5})")
	    c0 = os.clock()
	    keyboard.push_keys({0.5})
	    io_chat.infof("runner probe: push_keys から戻った %.2f秒", os.clock() - c0)
	end, {priority=runner.PRIORITY_TOP})
    elseif arg1 == 'cancel' then
	io_chat.info("runner cancel:", tostring(runner.cancel(true)))
    elseif arg1 == 'stat' then
	-- レーンの中の待ち。ac runner stat reset で消去
	if arg2 == 'reset' then
	    runner.lane_wait_stat_reset()
	    io_chat.info("runner stat: reset")
	else
	    io_chat.info("runner stat: レーンの中の runner.wait (合計秒の多い順に 15 件)")
	    for i, e in ipairs(runner.lane_wait_stat()) do
		if i > 15 then
		    break
		end
		io_chat.printf("  n=%4d sum=%7.1f %s", e.n, e.sum, e.key)
	    end
	end
    else
	local name, priority, sec = runner.current()
	if name == nil then
	    io_chat.info("runner: idle")
	else
	    io_chat.infof("runner: %s priority=%d %.1f秒", name, priority, sec)
	end
    end
end

local function dispatch_command(subcommand, arg1, arg2, arg3, arg4, arg5)
    local player = windower.ffxi.get_player()
    local me = windower.ffxi.get_mob_by_target("me")
    local zone = windower.ffxi.get_info().zone
    subcommand = subcommand and subcommand:lower() or 'help'
    if control.debug then
	print("addon command:", subcommand, arg1, arg2)
    end
    -- start/stop, (諸々ABC順), help の並び
    if subcommand == 'start' then
        start()
    elseif subcommand == 'stop' then
        stop()
    elseif subcommand == 'all' then
	io_chat.notice("ac all ", arg1, arg2, arg3, arg4, arg5)
	-- ワープは全員で飛ぶ時だけ発動をずらす。受け取った側にも分かるよう
	-- 引数に印を付けて送る (ac warp all)
	if WARP_SUBCOMMANDS[arg1] and arg2 == nil then
	    arg2 = "all"
	end
	io_ipc.send_all("all", arg1, arg2, arg3, arg4, arg5)
	M.addon_command_handler(arg1, arg2, arg3, arg4, arg5)
    elseif subcommand == 'attack' or subcommand == 'att' or subcommand == 'at' then
	local onoff = argument_means_on(arg1)
	if onoff ~= nil then
	    control.attack = onoff
	    io_chat.info("attack mode "..arg1)
	else
	    io_chat.error("Usage: ac attack (on|off)")
	end
    elseif subcommand == 'build' or subcommand == 'b' then
	if arg1 == 'party' or arg1 == 'p'  then
	    io_chat.notice("パーティ作成開始")
	    io_ipc.send_all("build", "party")
	else
	    io_chat.error("Usage: ac build party")
	end
    elseif subcommand == 'calm' then
	local onoff = argument_means_on(arg1)
	if onoff ~= nil then
	    -- 実体は control.calm。settings.Calm は誰も読まないので
	    -- ac calm on/off が効いていなかった
	    control.calm = onoff
	    io_chat.info("ac calm "..arg1)
	else
	    io_chat.error("Usage: ac calm (on|off)")
	end
    elseif subcommand == 'contents' or subcommand == 'cont' then
	if arg1 ~= nil then
	    if not contents.set_contents(arg1) then
		contents.list_contents()
	    end
	end
	contents.show_contents()
    elseif subcommand == 'control' or subcommand == 'cnt' then
	if arg1 == 'automove' then
	    local onoff = argument_means_on(arg2)
	    control.automove = onoff
	    io_chat.info("ac control automove "..tostring(control.automove))
	elseif arg1 == 'provoke' then
	    if arg2 ~= nil and tonumber(arg2) ~= nil then
		control.provoke = tonumber(arg2)
	    else
		io_chat.error("ac control provoke <hp threshold>")
	    end
	    io_chat.info("ac control provoke", control.provoke)
	elseif arg1 == 'wstp' then
	    control.set_wstp(arg2)
	elseif arg1 == 'reactive' then
	    local onoff = argument_means_on(arg2)
	    if onoff ~= nil then
		control.reactive = onoff
	    else
		io_chat.error("ac control reactive (on|off)")
	    end
	    io_chat.info("ac control reactive "..tostring(control.reactive))
	else
	    io_chat.error("ac control automove | debug | provoke | reactive | wstp")
	end
    elseif subcommand == 'debug' then
	if  arg1 ~= nil then
	    local onoff = argument_means_on(arg1)
	    control.debug = onoff
	else
	    io_chat.error("ac debug {on|off}")
	end
	io_chat.info("ac debug "..tostring(control.debug))
    elseif subcommand == 'defeated' then
	-- 戦闘終了時の処理
	ac_defeated.done()
    elseif subcommand == 'dothebest' or subcommand == 'do' then
	io_chat.notice("本気出す(do the best)")
	acjob.dothebest(player)
    elseif subcommand == 'dropjunk' then
	io_chat.info("アイテム廃棄開始")
	drop_junk_items_in_inventory()
	io_chat.info("アイテム廃棄終わり")
    elseif subcommand == 'echo' then
	io_chat.info(arg1)
    elseif subcommand == 'enemy' then
	if arg1 == 'filter' then
	    control.enemy_filter = nil
	    if arg2 ~= nil then
		control.enemy_filter = { arg2 }
	    end
	    if arg3 ~= nil then
		control.enemy_filter = {arg2, arg3}
	    end
	    if arg4 ~= nil then
		control.enemy_filter = {arg2, arg3, arg4}
	    end
	    io_chat.info("ac enemy filter", control.enemy_filter)
	elseif arg1 == 'range' then
	    control.enemy_range = tonumber(arg2, 10)
	    io_chat.print("ac enemy range:", control.enemy_range)
	else
	    io_chat.error("ac enemy filter <enemy substring>")
	    io_chat.error("ac enemy range <enemy search range>")
	end
    elseif subcommand == 'enemyspace' or subcommand == 'es' then
	if arg1 == 'near' then
	    control.enemy_space = control.ENEMY_SPACE_NEAR
	elseif arg1 == 'manual' then
	    control.enemy_space = control.ENEMY_SPACE_MANUAL
	elseif arg1 == 'magic' then
	    control.enemy_space = control.ENEMY_SPACE_MAGIC
	elseif arg1 == 'role' then
	    control.enemy_space = control.ENEMY_SPACE_ROLE
	else
	    print("ac enemyspace (near|manual|magic|role)")
	end
    elseif subcommand == 'enterloop' then
        control.auto = true
        local i = 0
	local mob = windower.ffxi.get_mob_by_target("t")
        while control.auto do
            print("enter #"..i)
            i = i + 1
            push_keys({"enter"})
            runner.wait(2)
	    io_net.target_by_mob(mob)
	    local m = windower.ffxi.get_mob_by_target("t")
	    if m.id ~= mob.id then
		control.auto = false
	    end
	    runner.wait(1)
        end
    elseif subcommand == 'enterloop2' then
        control.auto = true
        while control.auto do
            print("down & enter")
            push_keys({"down", "enter"})
            runner.wait(3)
        end
    elseif subcommand == 'equip' then
	if arg1 == 'save' then
	    io_chat.info("% equip save")
	    ac_equip.equip_save(arg2)
	elseif arg1 == 'restore' then
	    io_chat.info("% equip restore")
	    ac_equip.equip_restore(arg2)
	elseif arg1 == 'show' then
	    ac_equip.equip_show(arg2)
	else
	    io_chat.error("ac equip (save|restore) [<bank_name>]")
	end
    elseif subcommand == 'finishblow' then
	if control.debug then
	    print("ac finishblow", arg1)
	end
	-- setFinish
    elseif subcommand == 'garden' or subcommand == 'g' then
	cmd_garden(zone, arg1)
    elseif subcommand == 'house' or subcommand == 'h' then
	if not aczone.in_moghouse(zone, me) then
	    io_chat.warn("モグハウス以外にいます zone: "..zone)
	    return
	end
	if arg1 == 'west' or arg1 == 'w' or  -- 西アドゥリン
	    arg1 == 'east' or arg1 == 'e' or  -- 東アドゥリン
	    arg1 == 'garden' or arg1 == 'g' then  -- モグガーデン
	    push_keys({"escape", "escape", "escape"})
	    local door_pos = {x=-1, y=-7}
	    ac_move.run_to_mob(door_pos)
	    runner.wait(1)
	    ac_move.look_forward()
	    windower.ffxi.run(false)
	    runner.wait(2)
	    push_keys({"enter"})
	    runner.wait(2)
	    push_keys({"enter"})
	    runner.wait(1)
	    push_keys({"up", "enter"})  -- 出るエリアを選択する
	    runner.wait(0.5)
	    if arg1 == 'west' or arg1 == 'w' then
		push_keys({"enter"})  -- 西アドゥリン
	    elseif arg1 == 'east' or arg1 == 'e' then
		push_keys({"down", "enter"})  -- 東アドゥリン
	    elseif arg1 == 'garden' or arg1 == 'g' then
		push_keys({"up", "enter"})  -- モグガーデン
	    else
		io_chat.error("ac house ???")
	    end
	else
	    io_chat.error("ac house west|east|garden")
	end
    elseif subcommand == 'inject' then
	if arg1 == 'currinfo1' or arg1 == 'currinfo2' then
	    -- 0x10F (Currency Menu) → 応答 0x113、0x115 (Currency 2 Menu) →
	    -- 応答 0x118。debug の時は、3 秒待って応答が無ければ知らせる
	    local req, res_id = 0x10F, 0x113
	    if arg1 == 'currinfo2' then
		req, res_id = 0x115, 0x118
	    end
	    local t0 = os.clock()
	    packets.inject(packets.new('outgoing', req, {}))
	    if control.debug then
		coroutine.schedule(function()
		    local rx = incoming_chunk.last_rx[res_id]
		    if rx == nil or rx < t0 then
			io_chat.warnf("%s: 0x%03X に応答 0x%03X が来ない",
				      arg1, req, res_id)
		    end
		end, 3)
	    end
	elseif arg1 == 'partylist' then  -- 落ちる
	    --local p = packets.new('outgoing', 0x078, {}) -- Party list request
	    --packets.inject(p)
	else
	    print("ac inject currinfo1 | currinfo2")
	end
    elseif subcommand == 'login' then
	push_keys({"enter"})
	runner.wait(1)
	push_keys({"enter"})
    elseif subcommand == 'logout' then
	io_chat.notice("#### Logout!!!")
	task.set_task_simple("input /logout", 1, 1)
    elseif subcommand == 'magic' or subcommand == 'magick' then
	role_Sorcerer.set_magic(arg1)
    elseif subcommand == 'loop' then
	local period = tonumber(arg1, 10)
	io_chat.notice("ac loop", period, ":", arg2, arg3, arg4)
	control.auto = true
	while control.auto do
	    M.addon_command_handler(arg2, arg3, arg4)
	    runner.wait(period)
	end
    elseif subcommand == 'move' then
	local route_table = aczone.get_route_table(zone)
	pull.base_pos = nil
        ac_move.auto_move_to(zone, {arg1, arg2}, route_table)
    elseif subcommand == 'moverev' then
	local route_table = aczone.get_route_table(zone)
	pull.base_pos = nil
        ac_move.auto_move_to(zone, {"-"..arg1}, route_table)
    elseif subcommand == 'party' then
	if arg1 == 'start' then
	    start_party()
	elseif arg1 == 'stop' then
	    stop_party()
	else
	    io_ipc.send_party("party", arg1, arg2, arg3, arg4, arg5)
	    M.addon_command_handler(arg1, arg2, arg3, arg4, arg5)
	end
    elseif subcommand == 'patrol' or subcommand == 'pat' then
	cmd_patrol(zone, arg1, arg2)
    elseif subcommand == 'point' then
        control.point_cheer = not control.point_cheer
        io_chat.print({"do point&cheer for ambus", control.point_cheer})
    elseif subcommand == 'pos' then  -- よく使うので ac 直下のまま
	print("zone id:"..zone)
        io_chat.print("zone id:"..zone)
	if me ~= nil and me.x ~= nil then
	    local x = math.round(me.x, 1)
	    local y = math.round(me.y, 1)
	    local z = math.round(me.z, 1)
	    print("me position  x="..x.."  y="..y.."  z="..z)
	    io_chat.print("me position  x="..x.."  y="..y.."  z="..z)
	else
	    io_chat.error("me position target me not found")
	end
    elseif subcommand == 'puller' then
	local onoff = argument_means_on(arg1)
	if onoff ~= nil then
            control.puller = onoff
            io_chat.info("ac puller "..arg1)
        else
            io_chat.error("Usage: ac puller (on|off)")
        end
    elseif subcommand == 'test' then
	if arg1 == 'checkbags' then
	    io_chat.print(acitem.check_inventory_freespace())
	    io_chat.print(acitem.check_bags_freespace())
	elseif arg1 == 'linked' then
	    local mob = windower.ffxi.get_mob_by_target("t")
	    if mob == nil then
		print("no target")
	    else
		print("ac linked => ", acmob.is_mob_linked(mob))
	    end
	elseif arg1 == 'nearest' then
	    local prefer_condition = {
		range = control.enemy_range,
		prefer_mobs = utils.table.merge_lists(acmob.more_attractive_enemy_list,
						     role_Leader.preferred_enemy_list),
		name_match = control.enemy_filter,
	    }
	    local prefer_mob = acmob.search_nearest_mob(pull.base_pos, prefer_condition)
	    local condition = {
		range = control.enemy_range,
		name_match = control.enemy_filter,
	    }
	    local mob = acmob.search_nearest_mob(pull.base_pos, condition)
	    io_chat.print("nearest prefer_mob=====================")
	    io_chat.print(prefer_mob)
	    io_chat.print("nearest mob =====================")
	    if mob == nil or prefer_mob == nil or prefer_mob.name ~= mob.name then
		io_chat.print(mob)
	    else
		io_chat.print("same name monster")
	    end
	else
	    print("ac test checkbags|linked|nearest")
	end
    elseif subcommand == 'record' or subcommand == 'rec' then
	if arg1 == 'char' then
	    io_chat.info("ac record char")
	    ac_record.record_char()
	elseif arg1 == 'spells' then
	    io_chat.info("ac record spells")
	    ac_record.record_spells()
	end
    elseif subcommand == 'reload' then
	io_chat.notice("ac reload (myself)")
	if arg1 == nil then
	    task.set_task_simple("lua u AC; wait 1; lua l AC", 0, 1)
	else
	    task.set_task_simple("lua u AC; wait 1; lua l AC ; wait 2 ; ac contents "..arg1, 0, 1)
	end
    elseif subcommand == 'roundtrip' then
	local n = tonumber(arg1, 10)
	control.auto = true
	while control.auto do
	    keyboard.longpush_key("s", 3.0)  -- 後ろに下がる
	    runner.wait(n)
	end
    elseif subcommand == 'show' then
	if arg1 == 'auto' then
	    io_chat.notice("ac show auto")
	    io_chat.info("control.auto", control.auto)
	    io_chat.info("ac/move.auto", ac_move.auto)
	    io_chat.info("ac/works survey.auto, boost.auto:",
			 works.survey.auto, works.boost.auto)
	elseif arg1 == 'tank' then
	    -- パーティのタンク役と、メンバーごとの敵のターゲットを引き受けた秒
	    local tank = role.party_tank()
	    if tank == nil then
		io_chat.info("タンク役: 決められない")
	    else
		io_chat.infof("タンク役: %s (%s) 理由=%s 引き受け %.0f 秒",
			      tank.mob.name, tostring(tank.job), tank.by, tank.score)
	    end
	    local party = windower.ffxi.get_party()
	    for i = 0, 5 do
		local member = party["p"..i]
		if member ~= nil and member.mob ~= nil then
		    local info = ac_party.member_table[member.mob.id]
		    io_chat.printf("  %s (%s) 引き受け %.0f 秒", member.name,
				   tostring(info and info.main_job), role.hold_score(member.mob.id))
		end
	    end
	elseif arg1 == 'char' then
	    ac_char.print()
	elseif arg1 == 'chatcolor' then
	    for i, desc in ipairs({"白", "赤紫", "オレンジ", "ピンク","水色", "エメラルド","紫", "明赤紫", "白", "肌色"}) do
		io_chat.set_next_color(i)
		io_chat.printf("Color:%d => %s", i, desc)
	    end
	elseif arg1 == 'control' then
	    control.show()
	elseif arg1 == 'inventory' then
	    acitem.show_inventory()
	elseif arg1 == 'listener' then
	    incoming_text.show_listener()
	    acevent.show_listener()
	elseif arg1 == 'mob' then
	    show_mob()
	elseif arg1 == 'party' then
	    ac_party.show_party_members()
	elseif arg1 == 'roll' then
	    if not acjob.show(player, "roll", arg2) then
		io_chat.warn("ac show roll: 今のメインジョブに roll 表示はありません")
	    end
	elseif arg1 == 'song' then
	    if not acjob.show(player, "song", arg2) then
		io_chat.warn("ac show song: 今のメインジョブに song 表示はありません")
	    end
	elseif arg1 == 'task' then
	    task.print()
	else
	    io_chat.print("ac show { auto | char | chatcolor | control | inventory | listener | mob | party | roll [all] | song [all] | task }")
	end
    elseif subcommand == 'shutdown' then
	io_chat.notice("#### Shutdown!!!")
	task.set_task_simple("input /shutdown", 1, 1)
    elseif subcommand == 'test' then
        print("test command")
        acmob.PartyTargetMob()
    elseif subcommand == 'runner' then
	cmd_runner(arg1, arg2)
    elseif subcommand == 'task' and arg1 == 'stat' then
	if arg2 == 'reset' then
	    task.stat_reset()
	    io_chat.info("task stat: reset")
	else
	    task.stat_show()
	end
    elseif subcommand == 'tick' and arg1 == 'stat' then
	if arg2 == 'reset' then
	    tick_stat_reset()
	    io_chat.info("tick stat: reset")
	else
	    tick_stat_show()
	end
    elseif subcommand == 'tick' then
	local period = tonumber(arg1, 10)
	if period ~= nil and 0.1 < period and period < 10 then
	    control.period = period
	else
	    print("ac tick <period> illegal:", arg1)
	end
    elseif subcommand == 'timer' then
	cmd_timer(arg1)
    elseif subcommand == 'toward' or subcommand == 'to' then
	local name_abbreviation_map = { -- 省略形
	    geo = "Geomantic Reservoir",
	    coffer = "Treasure Coffer",
	    airele = "Air Elemental",
	    darkele = "Dark Elemental",
	    faf = "Fafnir",
	    -- chest = "Treasure Chest",
	}
	local mob_name = name_abbreviation_map[arg1]
	if mob_name == nil then
	    mob_name = arg1
	end
	local mob = windower.ffxi.get_mob_by_name(mob_name)
	control.auto = true
	pull.base_pos = nil
	local counter = 0
	while control.auto and mob == nil do
	    if counter == 0 then
		io_chat.errorf("not found mob name:%s", mob_name)
		counter = counter + 1
	    else
		counter = counter + 1
		if counter > 10 then counter = 0 end
	    end
	    runner.wait(1)
	    mob = windower.ffxi.get_mob_by_name(mob_name)
	end
	if mob ~= nil then
	    io_chat.noticef("found mob name:%s", mob_name)
	    ac_move.run_to_mob(mob)
	else
	    io_chat.errorf("give up found mob name:%s", mob_name)
	end
    elseif subcommand == 'use' then
	cmd_use(arg1)
    elseif WARP_SUBCOMMANDS[subcommand] then
	M.warp_with_equip(subcommand, 10, arg1 == "all")
    elseif subcommand == 'ws' then
        change_ws(arg1)
    elseif subcommand == 'wstp' then
	control.set_wstp(arg1)
    elseif subcommand == 'help' then
        io_chat.print('AC (AccountCluster)  v' .. _addon.version .. 'subcommands:')
        io_chat.print('//ac [options]')
        io_chat.print('    start              - Starts auto attack')
        io_chat.print('    stop               - Stops auto attack')
        io_chat.print('    all warp           - All member action')
	io_chat.print('    attack on|off      - Change attack mode')
	io_chat.print('    debug ...          - Debug information')
	io_chat.print('    defeated           - Defeated Process')
	io_chat.print('    dropjunk           - Drop JunkItem')
	io_chat.print('    echo               - Echo Arbitrary Text to Chat')
	io_chat.print('    enterloop          - Enter press loop')
	io_chat.print('    finish             - Finish method for fight')
	io_chat.print('    inject             - Inject Packet')
	io_chat.print('    magic fire|ice|... - Set MB Magic attribute')
        io_chat.print('    move <route>       - Auto move')
	io_chat.print('    moverev <route>    - Auto move reverse')
        io_chat.print('    party build|warp   - Party action')
	io_chat.print('    point              - Point action for ambus')
	io_chat.print('    pos                - Show current position')
        io_chat.print('    puller on|off      - Change puller mode')
	io_chat.print('    record char|spells - Record Status to LogFile')
	io_chat.print('    reload             - Reload AC process')
	io_chat.print('    roundtrip <period> - RoundTrip zone')
	io_chat.print('    runner [probe|cancel|stat [reset]] - Show/test action lane')
        io_chat.print('    show mob|...       - Show something')
	io_chat.print('    tick <period>      - Change tick period')
	io_chat.print('    tick stat [reset]  - Show blocking time in tick')
	io_chat.print('    task stat [reset]  - Show cast time and spare duration')
        io_chat.print('    use silt|...       - Use Item')
        io_chat.print('    ws any|...         - Change weapon skill')
        io_chat.print('    help               - Displays this help text')
        io_chat.print(' ')
        io_chat.print('AC will automate account cluster something.')
        io_chat.print('To start AC without commands use the key:  Ctrl+D')
        io_chat.print('To stop AC attacks in the same manner:  Atl+D')
    else
        io_chat.error("See ac help!!!")
    end
end

-- キャラを操作して待つサブコマンドは、レーン (runner) のジョブとして動かす。
-- 以前は addon command の coroutine で tick と並行に動き、tick の task や
-- 自動処理と入力がぶつかっていた。
--   exclusive: メニューやキー操作。走っている間 tick は体を動かさない
--   shared:    中断できるジョブ。tick は止めない (指輪ワープの待ちの間も
--              戦闘や回復を続ける為)
-- 載せないもの: 即時に終わるもの (stop を含む。レーンが埋まっていても
-- 効かないと困る)、待つだけ・他のコマンドを呼ぶだけのもの (loop, timer,
-- toward)
local LANE_COMMANDS = {
    garden = "exclusive", g = "exclusive",
    house = "exclusive", h = "exclusive",
    patrol = "exclusive", pat = "exclusive",
    use = "exclusive",
    login = "exclusive",
    dropjunk = "exclusive",
    enterloop = "exclusive", enterloop2 = "exclusive",
    warp = "shared", dim = "shared", holla = "shared", mea = "shared",
    roundtrip = "shared",
}

function M.addon_command_handler(subcommand, arg1, arg2, arg3, arg4, arg5)
    local mode = LANE_COMMANDS[subcommand and subcommand:lower() or ""]
    if mode == nil then
	dispatch_command(subcommand, arg1, arg2, arg3, arg4, arg5)
	return
    end
    -- 手で打ったコマンドは一度きりなので、レーンが埋まっていたら空くまで
    -- 待つ。自動移動 (MIDDLE) より強いので、移動中なら移動を止めて動く
    runner.start_wait("cmd "..subcommand, function()
	dispatch_command(subcommand, arg1, arg2, arg3, arg4, arg5)
    end, {priority = runner.PRIORITY_HIGH, interruptible = mode ~= "exclusive"})
end

-- 乱数の初期化。
-- Lua 5.1 は seed 未設定だと毎回同じ乱数列になる。複垢で同時に起動すると
-- 全員が同じ間隔・同じ判断で動いてしまうので、キャラ固有の値を混ぜる。
local seed_random = function()
    local seed = os.time()
    local player = windower.ffxi.get_player()
    if player ~= nil and player.id ~= nil then
	seed = seed + player.id
    end
    math.randomseed(seed)
    math.random(); math.random()  -- 初回の偏りを捨てる
end

windower.register_event('load', function()
    seed_random()
    ws.init()
    local zone = windower.ffxi.get_info().zone
    -- ロード時は既にそのゾーンに居るので、ゾーンイン完了 (outgoing 0x011) は
    -- もう飛んだ後。待たせると自動移動がここで止まってしまう
    zonein.assume_done()
    zone_change.zone_in_handler(zone, nil, true)
    -- command, delay, duration
    task.set_task_simple("ac inject currinfo1", 2, 1)
    task.set_task_simple("ac inject currinfo2", 4, 1)
    task.set_task_simple("//record char", 6, 1)
    -- 全ての準備が整ってから tick 起動。
    -- functions.loop は interval を呼び出し時に捕まえてしまうので、
    -- ac tick <period> で control.period を変えても効かなかった。
    -- 毎周 control.period を読み直す自前ループにする
    -- tick は毎回 runner.run_protected で動かす。例外が出てもエラーを表示して
    -- 次の周期から続ける。以前はループの coroutine ごと死に、リロードする
    -- まで沈黙していた (pcall は yield をまたげないので包めなかった)
    coroutine.schedule(function()
	while true do
	    -- 開始から次の開始までを control.period にする。tick がそれより
	    -- 長くかかったら、溜まった分は取り戻さず次の 1 回だけをすぐ始める
	    local started = os.clock()
	    runner.run_protected("tick", tick)
	    runner.wait(math.max(TICK_MIN_WAIT_SEC,
				 started + control.period - os.clock()))
	end
    end, 0)
end)

windower.register_event('login', function()
    -- ws.init()  -- このタイミングだと前のキャラのジョブが反映される
    seed_random()  -- load 時に player が nil だった場合の取り直し
    ac_equip.init()  -- 前のキャラのバッグ内位置で装備し直さない
    contents.login()
end)

windower.register_event('logout', function()
    zone_change.logout()  -- 前のキャラのゾーンを次のログインに持ち越さない
    contents.logout()
    ac_equip.init()
    -- ゾーン由来の上書きは、そのゾーンの zone_out でしか外れない。
    -- ログイン時は zone_out が走らないので、ここで外しておく
    contents.clear_zone_override()
    -- パーティ情報が届くまでの間、前のキャラのものを使わせない
    ac_party.leader_id = nil
    ac_party.member_table = {}
    ac_buff.reset()  -- 前のキャラのバフ残り時間で判断させない
    acinspect.alliance_table = {}
    battle.orig_equip_right_ring_item_id = nil  -- 前のキャラの指輪を付けない
    acprob.prob_recast_time = {}  -- 前のキャラのリキャストで待たせない
    -- command, delay, duration
    task.set_task_simple("//record char", 0, 1)
end)

windower.register_event('job change', function()
    ws.init()
    ac_equip.init()
    -- command, delay, duration
    task.set_task_simple("ac inject currinfo1", 2, 1)
    task.set_task_simple("ac inject currinfo2", 3, 1)
    task.set_task_simple("//record char", 6, 1)
end)

windower.register_event('status change', function(new, old)
    local acstatus = require 'status'
    -- command, delay, duration
    acstatus.status_change_handler(new, old)
end)

--- ゾーンが変わったら停止する。以前はリーダーだけで、メンバーは auto の
--- まま残り、リーダーを待たずに敵を探したり戦ったりしていた
windower.register_event('zone change', function(zone, prev_zone)
    zonein.notify_change()
    ac_record.record_char()
    ac_record.record_spells()
    task.init()
    control.auto = false
    ac_move.stop()  -- レーンで動いている移動も止める
    use_silt = false
    use_beads = false
    use_faith = false
    control.point_cheer = false
    -- windower はログイン直後に zone == prev_zone を返す。ここでは潰さず、
    -- ログインかどうかの判断は zone_change_handler に任せる
    zone_change.zone_change_handler(zone, prev_zone)
    ws.init()
    -- command, delay, duration
    task.set_task_simple("ac inject currinfo1", 2, 1)
    task.set_task_simple("ac inject currinfo2", 4, 1)
    task.set_task_simple("//record char", 6, 1)
    control.enemy_filter = control.INIT_VALUES.enemy_filter
    control.enemy_range = control.INIT_VALUES.enemy_range
    control.puller = control.INIT_VALUES.puller
    control.wstp = control.INIT_VALUES.wstp
    pull.base_pos = nil
end)

windower.register_event('incoming chunk', function(id, data, modified, injected, blocked)
    incoming_chunk.incoming_handler(id, data, modified, injected, blocked)
end)

windower.register_event('outgoing chunk', function(id, data, modified, injected, blocked)
    outgoing_chunk.outgoing_handler(id, data, modified, injected, blocked)
end)

windower.register_event('incoming text', function(data, modified, original_mode, modified_mode, blocked)
   -- 重複メッセージ見るとこれなので一旦はじく
   if original_mode == 152 then return end
   incoming_text.incoming_handler(data, modified, original_mode, modified_mode, blocked)
end)

windower.register_event('gain experience', function(amount, chain_number, limit)
    ac_record.record_char()
    ac_record.record_spells()
end)

windower.register_event('level up', function(level)
    ac_record.record_char()
    ac_record.record_spells()
end)

--[[
windower.register_event('pipe message', function(message)
    io_chat.notice(message)
end)
]]

--Copyright 2025, yoya@awm.jp
--All rights reserved.

--Redistribution and use in source and binary forms, with or without
--modification, are permitted provided that the following conditions are met:

--    * Redistributions of source code must retain the above copyright
--      notice, this list of conditions and the following disclaimer.
--    * Redistributions in binary form must reproduce the above copyright
--      notice, this list of conditions and the following disclaimer in the
--      documentation and/or other materials provided with the distribution.
--    * Neither the name of <addon name> nor the
--      names of its contributors may be used to endorse or promote products
--      derived from this software without specific prior written permission.

--THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
--ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
--WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
--DISCLAIMED. IN NO EVENT SHALL <your name> BE LIABLE FOR ANY
--DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
--(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
--LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
--ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
--(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
--SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
