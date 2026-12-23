--- Move
--- 移動処理。向き変更もここ

local M = {}
-- このファイルの中だけで使う関数。定義 (function 名前) より前で使う所が
-- あるので、先に local で宣言しておく (グローバルにしない)
local _auto_move_to, auto_move_to, contain_pos, move_to, move_to_action, move_to_action_faith, nearest_idx, stop

local utils = require 'utils'
local res = require 'resources'
local runner = require 'runner'
local array_reverse = utils.table.array_reverse

local control = require 'control'
local io_chat = require 'io/chat'
local command = require 'command'
local keyboard = require 'keyboard'
local push_keys = keyboard.push_keys
local longpush_key = keyboard.longpush_key

local contents = require 'contents'
local ac_pos = require 'ac/pos'
local distance = ac_pos.distance
local current_pos = ac_pos.current_pos

local io_net = require 'io/net'
local acmob = require 'mob'
local get_mob_position = acmob.get_mob_position
local acitem = require 'item'

local ac_party = require 'ac/party'
local incoming_text = require 'incoming/text'
local pstatus = require 'player_status'
local pull = require 'pull'
local role = require 'role'

--
-- 走行の意図
--
-- windower.ffxi.run は「止めるまで走り続ける」ので、走り出した後に return する
-- 経路が 1 つ増えるたびに、そこへ run(false) を書き足す事になっていた。書き
-- 忘れると、直前の向き (待機中に base_pos へ戻る向き等) へ走り続ける。
--
-- そこで「今 tick 走りたいか」を意図として持ち、tick の末尾で
-- apply_run() が「誰も走りたいと言わなかった tick なら止める」を引き受ける。
-- 走り出しは今まで通り即座に効くので、tick 内で向きを出し直すループ
-- (role/Follower.follow_leader 等) はそのまま動く。
--
-- run を直接呼んでよいのは、自分で最後まで面倒を見る自動移動 (_auto_move_to)
-- と、まだ移していない contents/ works だけ。role/ と battle/ はここを通す。
local run_wanted = nil   -- この tick に want_run / want_stop が呼ばれたか
local run_active = false -- ここが走らせている最中か

-- 走る。向きは毎 tick 出し直す前提 (相対座標なので tick をまたぐと古くなる)
M.want_run = function(dx, dy)
    run_wanted = true
    windower.ffxi.run(dx, dy)
    run_active = true
end

-- 止める
M.want_stop = function()
    run_wanted = false
    if run_active then
	windower.ffxi.run(false)
	run_active = false
    end
end

-- tick の末尾で 1 度だけ呼ぶ。tick_serial のどこで return しても通るよう、
-- AC.lua の tick() から呼ぶ事
M.apply_run = function()
    -- 移動を一時停止して戦っている間は、戦闘 (battle/melee) が走行を持つ
    if M.auto and not M.battle_paused then
	-- 自動移動が走行を持っている。触らない
	run_wanted = nil
	return
    end
    if run_wanted == nil and run_active then
	-- 誰も走りたいと言わなかった。止め忘れの経路はここで回収する
	windower.ffxi.run(false)
	run_active = false
    end
    run_wanted = nil
end

local turn_to_front = function(target)
    local push_numpad5 = 'setkey numpad5 down; wait 0.1; setkey numpad5 up'
    command.send(push_numpad5..'; wait 0.5; '..push_numpad5)
end
M.turn_to_front = turn_to_front

local turn_to_pos = function(x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    --- atan2 のままだと右を向くので、90度の補正
    local dir = math.atan2(dx, dy) - 3.14/2
    windower.ffxi.turn(dir)
end
M.turn_to_pos = turn_to_pos

M.run_to_mob = function(mob)
    local me = windower.ffxi.get_mob_by_target("me")
    local dx = mob.x - me.x
    local dy = mob.y - me.y
    local dir = math.atan2(dx, dy) - 3.14/2
    windower.ffxi.turn(dir)
    windower.ffxi.run(dx, dy)
end

M.turn_to_target = function(target)
---    print("turn_to_target:"..target)
    local mob = windower.ffxi.get_mob_by_target(target)
    if mob == nil then
---        print("turn_to_target: target:"..#target.." not found")
        return false
    end
    local me = windower.ffxi.get_mob_by_target("me")
    turn_to_pos(me.x, me.y, mob.x, mob.y)
end

function nearest_idx(pos, posTable)
    local near_idx = nil
    local near_dis = 99999
    for i, p in ipairs(posTable) do
        if p.x ~= nil then
            local d = distance(pos, p)
            if d < near_dis then
                near_idx = i
                near_dis = d
            end
        end
    end
    return near_idx
end

-- 別ルートを経由して dest へ向かう時の中継点を選ぶ、つもりだった関数。
-- 書きかけのまま止まっており、呼び出し元もない。未実装であることを
-- 隠さないよう nil を返すだけにしてある。
function M.relay_idx(pos, dest, route_table)
    return nil
end

-- 指定した方向に向く
local turn_to = function(pos)
    local me = current_pos()
    if me == nil then
	return
    end
    local dx = pos.x - me.x
    local dy = pos.y - me.y
    --- atan2 のままだと右を向くので、90度の補正
    local dir = math.atan2(dx, dy) - 3.14/2
    windower.ffxi.turn(dir)
end
M.turn_to = turn_to

-- 視界を前を向ける
local look_forward = function()
    local push_numpad5 = 'setkey numpad5 down; wait 0.1; setkey numpad5 up'
    command.send(push_numpad5..'; wait 0.5; '..push_numpad5)
end
M.look_forward = look_forward

--
-- move_to
--

-- 自動移動の最中か。レーン (runner) の "move" ジョブが立て、on_end が下ろす。
-- tick や zone/change はこれを見て、移動中の処理を飛ばす
M.auto = false
-- 移動中に交戦して、一時停止しているか (wait_battle_over)
M.battle_paused = false

-- 交戦が終わってから、次の敵に絡まれていないか見て動き出すまでの秒
local BATTLE_RESUME_SEC = 2
-- 1 回の戦闘を待つ上限
local BATTLE_MAX_SEC = 600
-- ヘヴィが治るのを待つ上限。治った知らせを取りこぼしても止まり続けないため
local WEIGHT_MAX_SEC = 180

local function engaged()
    local p = windower.ffxi.get_player()
    return p ~= nil and p.status == pstatus.ENGAGED
end

-- PT メンバー (自分以外) の誰かが交戦中か。見えている (近くにいる) メンバーだけ
local function party_engaged()
    local party = windower.ffxi.get_party()
    for i = 1, 5 do
	local member = party and party["p"..i]
	if member ~= nil and member.mob ~= nil and member.mob.status == pstatus.ENGAGED then
	    return true
	end
    end
    return false
end

-- 最後に殴られてから、この秒数は絡まれているとみなす
local ATTACKED_SEC = 10

-- 自分か PT の誰かが敵に殴られているか、追われているか (role.party_enemies)。
-- まだ誰も交戦していなくても true。
-- 反撃しない設定の時と、戦えないマウント中は、止まっても殴られ続ける
-- だけなので見ない
local function attacked()
    local p = windower.ffxi.get_player()
    return control.reactive and p ~= nil and p.status ~= pstatus.MOUNTED and
	role.party_attacker(ATTACKED_SEC) ~= nil
end

-- 自分か PT の誰かが戦っているか、敵に殴られているか
local function fighting()
    return engaged() or party_engaged() or attacked()
end
M.fighting = fighting

-- ヘヴィのメンバーがいれば、治るまで待つ。足が遅いまま走り出すと、その人が
-- 置いていかれる。治すのは role/Weight。敵に絡まれたら待つのをやめる
local function wait_weight_over()
    local weighted = role.weighted_members()
    if #weighted == 0 then
	return
    end
    local names = {}
    for _, w in ipairs(weighted) do
	table.insert(names, w.name)
    end
    io_chat.infof("move: ヘヴィが治るのを待つ (%s)", table.concat(names, ", "))
    if not runner.wait_until(function()
	    return not M.auto or fighting() or #role.weighted_members() == 0
	end, WEIGHT_MAX_SEC, 0.5) then
	io_chat.warnf("move: %d 秒待ってもヘヴィが治らないので進む", WEIGHT_MAX_SEC)
    end
end

-- 移動中に自分か PT の誰かが交戦したり殴られたりしたら、走るのをやめて
-- 戦闘に任せ、全員の交戦が終わってから移動を続ける。自分が交戦していない
-- 間は、AC.lua の tick (battle.move_fight_tick) がその敵と交戦しに行く。
-- 戦った時は true。戦闘不能になった時や、移動が止められた時は false と理由
local function wait_battle_over()
    if not fighting() then
	return true, nil
    end
    io_chat.info(engaged() and "move: 交戦したので移動を止める"
		 or party_engaged() and "move: PT が交戦したので移動を止める"
		 or "move: 絡まれたので移動を止める")
    windower.ffxi.run(false)
    M.battle_paused = true
    local me = windower.ffxi.get_player()
    if me ~= nil and me.status == pstatus.RESTING then
	command.send('input /heal off')  -- 座ったままでは交戦できない
    end
    repeat
	runner.wait_until(function() return not M.auto or not fighting() end,
			  BATTLE_MAX_SEC, 0.5)
	if M.auto then
	    runner.wait(BATTLE_RESUME_SEC)  -- 続けて絡まれたら、また待つ
	end
	if M.auto and not fighting() then
	    wait_weight_over()
	end
	if M.auto and not fighting() and contents.type == contents.Sortie then
	    M.battle_paused = false  -- 箱へ走る間は移動中と同じ扱い
	    contents.sortie.touch_chests()
	    M.battle_paused = M.auto and fighting()  -- 絡まれたら、また戦う
	end
    until not M.auto or not fighting()
    M.battle_paused = false
    local p = windower.ffxi.get_player()
    if p ~= nil and p.status == pstatus.DEAD then
	return false, "戦闘不能"
    end
    if not M.auto then
	return false, "移動が止められた"
    end
    io_chat.info("move: 交戦が終わったので移動を再開する")
    return true, nil
end
local MOVE_JOB = "move"

-- 自動移動を止める。レーンで動いている移動も中断する (次の wait から戻らない)
function stop()
    M.auto = false
    M.battle_paused = false
    if runner.current() == MOVE_JOB then
	runner.cancel(true)
    end
end
M.stop = stop


function contain_pos(route, pos)
    for i, p in ipairs(route) do
	local d = 1
	if p.d ~= nil then
	    d = p.d + 1
	end
	if p.x ~= nil and distance(p, pos) < d then
	    return true
	end
    end
    return false
end

-- 「フェイスの呼び出し上限数に達しています」が出た時刻 (os.clock)。
-- 呼んでいる途中のジョブが止められてもリスナーが残らないよう、一度だけ登録する
local faith_limit_at = nil
incoming_text.add_listener("フェイスの呼び出し上限数に達しています", function()
    faith_limit_at = os.clock()
end)

function move_to_action_faith(f)
    if not ac_party.iam_leader() then
	print("move_to_action_faith not iam_leader")
	return -- リーダーじゃないとフェイスを呼べないので
    end
    local faith_list = f
    if type(f) == "string" then
	if f == "ambus" then
	    faith_list = { "ヴァレンラール", "モンブロー",
			  "テルセウス", "コルモル", "シルヴィ(UC)" }
	elseif f == "balance" then
	    faith_list = { "ヴァレンラール", "モンブロー",
			  "ヨアヒム", "コルモル", "シルヴィ(UC)" }
	elseif f == "cursna" then
	    faith_list = { "イングリッド", "モンブロー",
			   "ヨアヒム", "コルモル", "シルヴィ(UC)" }
	elseif f == "guard" then
	    faith_list = { "ブリジッド", "サクラ", "モーグリ", }
	elseif f == "raise" then
	    faith_list = { "モンブロー", "フェリアスコフィン",
			  "ブリジッド", "クピピ", "コルモル" }
	else
	    faith_list = { "ヨアヒム", "クピピ",
			  "ブリジッド", "モーグリ", "サクラ" }
	end
    end
    windower.ffxi.run(false)
    runner.wait(1)
    -- 以前は count_member (AC が追っているメンバー表) から呼ぶ数を決めて
    -- いたが、実際より少なく数えて呼びすぎ、「上限数に達しています」で
    -- 1 体 7 秒ずつ無駄にしていた (issue #4)。1 体ごとに実際の人数を数え、
    -- 上限のメッセージが出たらそこでやめる
    local started_at = os.clock()
    for _, name in ipairs(faith_list) do
	if faith_limit_at ~= nil and faith_limit_at >= started_at then
	    io_chat.info("フェイス: 呼び出し上限なので残りは呼ばない")
	    break
	end
	if ac_party.party_size() >= 6 then
	    io_chat.info("フェイス: パーティが 6 人なので残りは呼ばない")
	    break
	end
	command.send('input /ma '..name..' <me>')
	runner.wait(7.0)
    end
    --[[
    for _, f in ipairs(faith_list) do
	command.send('input /ma '..f..' <me>')
	runner.wait(7.0)
	end
    ]]
end

function M.wait_for_mob_by_name(name)
    local found = false
    local count = 0
    -- ターゲットが見えるまで待つ
    while not found do
	count = count + 1
	if count > 10 then
	    return false
	end
	local mob = windower.ffxi.get_mob_by_name(name)
	if mob == nil or mob.name ~= name then
	    io_chat.warnf("ac/move.action_touch not found:%s %d/10",
			  name, count)
	    runner.wait(0.5)
	else
	    found = true
	end
    end
    return true
end

-- touch するとメニューが開くギミック
local menu_gimmick_names = { "Home Point", "Waypoint", "Survival Guide" }

local is_menu_gimmick = function(name)
    for _, n in ipairs(menu_gimmick_names) do
	if string.find(name, n, 1, true) then
	    return true
	end
    end
    return false
end

function M.action_touch(name)
    M.wait_for_mob_by_name(name)
    -- ターゲットを合わせる。0x058 は効かないことがあるので、合うまで tab で
    -- 回す。合わないまま enter を押すと一番近い別のキャラを touch してしまう
    local mob = io_net.find_mob_by_name(name)
    if mob == nil then
	io_chat.errorf("ac/move.action_touch not found:%s)", name)
	return false
    end
    if not io_net.target_by_mob_ex(mob, function() return M.auto end) then
	io_chat.errorf("ac/move.action_touch cannot target:%s", name)
	return false
    end
    -- メニューが開かなかった時に原因を見られるよう、各段階の状態を覚えておく
    local history = {}
    local function note(label)
	local t = windower.ffxi.get_mob_by_target("t")
	local player = windower.ffxi.get_player()
	table.insert(history, string.format("%s:標的=%s,ロック=%s,menu=%s",
	    label, t and t.name or "なし",
	    tostring(player and player.target_locked),
	    tostring(windower.ffxi.get_info().menu_open)))
    end
    local tries = is_menu_gimmick(name) and 2 or 1
    for attempt = 1, tries do
	if attempt > 1 then
	    -- 1 回目で開かなかった。標的を合わせ直して押し直す
	    io_chat.warnf("ac/move.action_touch 押し直す:%s", name)
	    mob = io_net.find_mob_by_name(name) or mob
	    if not io_net.target_by_mob_ex(mob, function() return M.auto end) then
		io_chat.errorf("ac/move.action_touch cannot target:%s", name)
		return false
	    end
	end
	note("掴んだ")
	utils.target_lockon(true) -- ロックする
	runner.wait(0.2)
	note("ロック後")
	push_keys({"enter"})  -- 無駄打ち
	runner.wait(0.1)
	note("enter1")
	push_keys({"enter"})  -- 本打ち
	--longpush_key("enter", 1.0)
	runner.wait(0.2)
	note("enter2")
	utils.target_lockon(false) -- ロックを外す
	runner.wait(0.5)
	note("ロック外し後")
	if not is_menu_gimmick(name) then
	    return true
	end
	-- メニューがすぐ出ない事がある。開く前にキーを送ると空振りする
	for _ = 1, 50 do  -- 最大 5 秒
	    if windower.ffxi.get_info().menu_open then
		if attempt > 1 then
		    io_chat.warnf("ac/move.action_touch 押し直して開いた:%s", name)
		end
		return true
	    end
	    runner.wait(0.1)
	end
	io_chat.warnf("ac/move.action_touch menu not opened:%s", name)
	-- 原因の切り分け用。遠くて空振りか、別のものを掴んだか、イベント中か
	local me = windower.ffxi.get_mob_by_target("me")
	local t = windower.ffxi.get_mob_by_target("t")
	local m = windower.ffxi.get_mob_by_index(mob.index)
	local player = windower.ffxi.get_player()
	io_chat.warnf("  touch 失敗の状態: 距離=%s 標的=%s(idx:%s) 狙い idx:%d valid:%s status=%s 自位置=(%.1f,%.1f)",
		      (me and m and m.x) and string.format("%.1f", math.sqrt((m.x - me.x)^2 + (m.y - me.y)^2)) or "?",
		      t and t.name or "なし", t and tostring(t.index) or "-",
		      mob.index, tostring(m and m.valid_target),
		      player and tostring(player.status) or "?",
		      me and me.x or 0, me and me.y or 0)
	io_chat.warnf("  経過: %s", table.concat(history, " | "))
	history = {}
    end
    return false
end

function M.action_trade(item_table)
    local mob = windower.ffxi.get_mob_by_target("t")
    acitem.trade_by_item_table(mob, item_table)
end

-- 魔法を今唱えられるか。覚えていて、メインかサポが習得レベル以上で、MP が
-- 足りて、リキャストが終わっていて、沈黙でない
local function can_cast_spell(spell_id)
    local spell = res.spells[spell_id]
    local player = windower.ffxi.get_player()
    local spells = windower.ffxi.get_spells()
    local recasts = windower.ffxi.get_spell_recasts()
    if spell == nil or player == nil or spells == nil or not spells[spell_id] or
	player.vitals.mp < spell.mp_cost or
	(recasts ~= nil and (recasts[spell_id] or 0) > 0) or
	utils.table.contains(player.buffs or {}, 6) then  -- 沈黙
	return false
    end
    for i, j in ipairs({
	    { id = player.main_job_id, level = player.main_job_level },
	    { id = player.sub_job_id, level = player.sub_job_level } }) do
	local need = j.id ~= nil and spell.levels[j.id] or nil
	-- 99 を超える値はジョブポイントのギフト (リフレシュIII・ストライII は 1200)。
	-- メインジョブで 99 の時だけ使える。覚えているかは get_spells で確かめてある
	if need ~= nil and need > 99 then
	    if i == 1 and (j.level or 0) >= 99 then
		return true
	    end
	elseif need ~= nil and (j.level or 0) >= need then
	    return true
	end
    end
    return false
end
M.can_cast_spell = can_cast_spell

function move_to_action(p, reverse)
    if (not reverse and p.a == "dismount") or (reverse and p.a=="mount") then
	command.send('input /dismount')
	runner.wait(3.0)
    end
    if p.enemy_filter ~= nil then
	io_chat.set_next_color(6)
	io_chat.print("enemy_filter:", p.enemy_filter)
	control.enemy_filter = p.enemy_filter
    end
    if p.a == "faith" then
	move_to_action_faith(p.faith_list)
    end
    if p.a == "insne" then
	print("insne")
	windower.ffxi.run(false)
	runner.wait(1)
	command.send('input /ma スニーク <me>; wait 7.5; input /ma インビジ <me>')
	runner.wait(16)
    end
    if p.a == "invisi" then
	print("invisi")
	windower.ffxi.run(false)
	runner.wait(1)
	-- インビジの魔法を唱えられる時は唱える。使えない時は、プリズムパウダーを使う
	if can_cast_spell(136) then
	    command.send('input /ma インビジ <me>')
	    runner.wait(7)
	else
	    acitem.use_item_include_bags(4164, 1) -- プリズムパウダー
	    runner.wait(1)
	end
    end
    if p.a == "invisi_cancel" then
	print("invisi cancel")
	windower.ffxi.run(false)
	runner.wait(1)
	windower.ffxi.cancel_buff(69) -- インビジキャンセル
    end
    if (not reverse and p.a == "mount") or (reverse and p.a=="dismount") then
	command.send('input /mount ラプトル')
	runner.wait(2.0)
    end
    if p.a == "sneak" then
	print("sneak")
	windower.ffxi.run(false)
	runner.wait(1)
	-- スニークの魔法を唱えられる時は唱える。使えない時は、サイレントオイルを使う
	if can_cast_spell(137) then
	    command.send('input /ma スニーク <me>')
	    runner.wait(7)
	else
	    acitem.use_item_include_bags(4165, 1) -- サイレントオイル
	    runner.wait(1)
	end
    end
    if p.auto ~= nil then
	control.auto = p.auto
	if p.auto then
	    pull.base_pos = {x=0, y=0, z=0}
	    get_mob_position(pull.base_pos, "me")  -- 帰還地点を更新
	end
    end
    if p.command ~= nil then
	command.send(p.command)
    end
    if p.enemy_range ~= nil then
	io_chat.info("enemy_range:"..p.enemy_range)
	control.enemy_range = p.enemy_range
    end
    if p.faith ~= nil then
	move_to_action_faith(p.faith)
    end
    if p.heal ~= nil then
	if p.heal then
	    command.send('input /heal on')
	else
	    command.send('input /heal off')
	end
    end
    if p.keys ~= nil then
	push_keys(p.keys)
    end
    if p.opendoor ~= nil then
	io_chat.warn("deplicated ac/move.opendoor, instead of use touch")
	M.action_touch(p.opendoor)
    end
    if p.puller ~= nil then
	control.puller = p.puller
	print("puller:", p.puller)
    end
    if p.show ~= nil then
	if p.show == "bag_empty_epace" then
	    local n = acitem.inventory_freespace_num()
	    io_chat.info("かばんの空きは"..n.."*99 = "..(n*99))
	end
    end
    if p.target ~= nil then
	print("target:"..p.target)
	while M.auto do
	    io_net.target_by_mob_name(p.target)
	    runner.wait(0.3)
	    local mob = windower.ffxi.get_mob_by_target("t")
	    if mob == nil or mob.name ~= p.target then
		-- print("tab")
		push_keys({"tab"})
		runner.wait(0.25)
	    elseif mob.distance <= 35.56 then
		utils.target_lockon(true)
		runner.wait(1)
		break
	    end
	end
    end
    if p.target_lockon ~= nil then
	utils.target_lockon(p.target_lockon)
    end
    if p.touch ~= nil and contents.type == contents.Sortie and
	contents.sortie.touched(p.touch) then
	io_chat.infof("move: %s は戦闘後に触ったので飛ばす", p.touch)
    elseif p.touch ~= nil then
	if not M.action_touch(p.touch) then
	    return false
	end
    end
    if p.trade ~= nil then
	M.action_trade(p.trade)
    end
    if p.w ~= nil then
	p.wait = p.w
	p.w = nil
    end
    if p.wait ~= nil then
	print("wait:"..p.wait)
	-- 待っている間に絡まれたら戦い、終わってから待ち直す
	while runner.wait_until(fighting, p.wait, 0.5) do
	    local ok, reason = wait_battle_over()
	    if not ok then
		io_chat.infof("move: %sので移動をやめる", reason)
		return false
	    end
	end
    end
    return true
end

function move_to(route, route_table, next_route, reverse)
    local pos = current_pos()
    local r1_list = {}  -- 各routeの一個目をリスト化
    local r1_list_name = {}
    if route_table == nil then
	io_chat.warn("route_table == nil (zone にルート定義が無い)")
	return
    end
    -- io_chat.print(route)
    for i, p in ipairs(route) do
	if p.route == nil and p.r ~= nil then
	    p.route = p.r
	end
        if p.route ~= nil then
            print("p.r="..(p.route))
	    -- move_to(p.r, route_table)
	    --[[
            local r = route_table[p.r]
            table[p.r] = r[1]
            table.insert(r1_list, r[1])
            table.insert(r1_list_name, p.r)
	    ]]
        end
    end
    if #r1_list > 0 then
        local idx = nearest_idx(pos, r1_list)
        local name = r1_list_name[idx]
        local r = route_table[name]
	if r == nil then
	    io_chat.set_next_color(3)
	    io_chat.printf("route name:%s is not found", name)
	    return
	end
        print(idx, name, r)
        move_to(r, route_table)
    end
    -- 続く 2 点の高さが Z_STEP_MAX 以上違う区間 (坂) には、間の点を
    -- 直線で補間して足す。下の判定は通った点どうしの高さで見ていて、
    -- 10 以上違うと「too far」(distance が別の階とみなす) と崖の判定で
    -- 移動を打ち切る。ルートは段差を通らない前提 (エジワの pec など)。
    -- z の無い点を挟む区間は、高さが分からないので補間しない
    local Z_STEP_MAX = 10
    local interpolated = {}
    local last = nil  -- 直前の座標の点
    for _, p in ipairs(route) do
	if p.x ~= nil then
	    if last ~= nil and last.z ~= nil and p.z ~= nil and
		math.abs(p.z - last.z) >= Z_STEP_MAX then
		local n = math.floor(math.abs(p.z - last.z) / Z_STEP_MAX) + 1
		for k = 1, n - 1 do
		    local t = k / n
		    table.insert(interpolated, {
			x = last.x + (p.x - last.x) * t,
			y = last.y + (p.y - last.y) * t,
			z = last.z + (p.z - last.z) * t,
		    })
		end
	    end
	    last = p
	end
	table.insert(interpolated, p)
    end
    route = interpolated
    print("moveFrom", math.round(pos.x, 2), math.round(pos.y, 2))
    local start_idx = nearest_idx(pos, route)
--    print('start_idx', start_idx)
    if distance(pos, route[start_idx]) > 64 then
        io_chat.error("not starting position")
        -- M.stop()
        return false
    end
    -- 一番近い点を通り過ぎていたら次の点から始める (逆走を防ぐ)。
    -- 次の座標点との線分に現在地から垂線を下ろし、交点が次の点側にあれば
    -- 通り過ぎたとみなす。一番近い点に動作が付いている時は飛ばさない
    local sp = route[start_idx]
    local np = route[start_idx + 1]
    if np ~= nil and np.x ~= nil then
        local plain = true
        for k in pairs(sp) do
            if k ~= 'x' and k ~= 'y' and k ~= 'z' and k ~= 'd' and k ~= 'desc' then
                plain = false
            end
        end
        local dot = (pos.x - sp.x) * (np.x - sp.x) + (pos.y - sp.y) * (np.y - sp.y)
        if plain and dot > 0 then
            print("moveFrom: passed route["..start_idx.."], start from next")
            start_idx = start_idx + 1
        end
    end
    local prev_pos= nil
    for i, p in ipairs(route) do
	if not M.auto then
	    break
	end
	if i <= 1 and p.x ~= nil then
	     do end  -- ひとつ目が座標の場合に skip
	elseif i < start_idx then
            print("skip route["..i.."] pos:("..tostring(p.x)..", "..tostring(p.y)..")")
        else
	    if p.route ~= nil then
		local r = route_table[p.route]
		move_to(r, route_table, nil, reverse)
	    end
	    if utils.table.count_keys(p) == 0 then
                -- {} の時はオートラン
		windower.ffxi.run(true)
            end
	    if p.stop ~= nil then
		if p.stop == "raives" then
		    windower.ffxi.run(false)
		    if contents.raives.arise() then
			-- M.stop()
			return false -- レイヴ発生中なら移動終了
		    end
		end
	    end
	    -- 座標へ走らない要素 (heal・touch 等) の前でも、絡まれていたら戦う
	    if fighting() then
		local ok, reason = wait_battle_over()
		if not ok then
		    io_chat.infof("move: %sので移動をやめる", reason)
		    return false
		end
	    end
	    if not move_to_action(p, reverse) then
		return false
	    end
            if p.x ~= nil then
		local x = p.x
		local y = p.y
		local d = p.d or 0
		while M.auto do  -- TODO: auto を見る
		    local player = windower.ffxi.get_player()
		    if player.status == pstatus.EVENT then
			runner.wait(1)  -- イベント中は一休み
		    else
			break  -- 移動の続きに戻る
		    end
		end
		if control.debug then
		    io_chat.print("moving to", i, x, y, d)
		end
		x = x + math.random(-d*100,d*100)/100
		y = y + math.random(-d*100,d*100)/100
		local dpos = {x=x,y=y,z=p.z}
		local curr_pos = current_pos()
		pull.base_pos = curr_pos  -- 帰還地点を更新
		if prev_pos ~= nil then
		    local far = distance(prev_pos, curr_pos)
		    if far > 128 then
			io_chat.warn("too far next move point")
			io_chat.printf("prev_pos(%d,%d) curr_pos(%d,%d) distance(%d) > 128",
				       prev_pos.x, prev_pos.y,
				       curr_pos.x, curr_pos.y, far)
			local zone_id = windower.ffxi.get_info().zone
			io_chat.printf("add midpoint (x=%d,y=%d) zone(%d) file",
				       (prev_pos.x + curr_pos.x)/2,
				       (prev_pos.y + curr_pos.y)/2, zone_id)
			-- M.stop()
			return false
		    end
		    if prev_pos.z ~= nil and curr_pos.z ~= nil then
			-- 崖が登れないので諦め。。処理おかしい???
			if prev_pos.z - 10 > curr_pos.z  then
			    print("prev_pos.z ,curr_pos.z", prev_pos.z ,curr_pos.z)
			    return false
			end
		    end
		    local vec1 = {x=curr_pos.x-prev_pos.x,y=curr_pos.y-prev_pos.y}
		    local vec2 = {x=dpos.x-curr_pos.x,y=dpos.y-curr_pos.y}
		    local similality = utils.vector.CosineSimilarity(vec1, vec2)
		    if similality < 0.5 then
			windower.ffxi.run(false)
			local t = (0.5 - similality) / 3
			-- print("similality:"..similality.." => coroutine.sleep "..t)
			runner.wait(t)
		    end
		end
		prev_pos = {x=curr_pos.x, y=curr_pos.y, z=curr_pos.z}
                -- 地形に引っかかって 0.5 まで近づけないと永久に回るので時間で打ち切る
                local move_deadline = os.time() + 60
                while (distance(current_pos(), dpos) > 0.5 and M.auto) do
		    if fighting() then
			local ok, reason = wait_battle_over()
			if not ok then
			    io_chat.infof("move: %sので移動をやめる", reason)
			    return false
			end
			-- 戦っていた分は、近づけない時間に数えない
			move_deadline = os.time() + 60
		    end
                    if os.time() > move_deadline then
                        io_chat.warnf("move: (%.1f,%.1f) に近づけないので打ち切る",
                                      dpos.x, dpos.y)
                        windower.ffxi.run(false)
                        return false
                    end
                    turn_to(dpos)
                    pos = current_pos()
		    if pos ~= nil and pos.x ~= nil then
			windower.ffxi.run(dpos.x - pos.x, dpos.y - pos.y)
			runner.wait(0.1)
		    else
			print("pos == nil or pos.x == nil pos:", pos)
			runner.wait(1.0)
		    end
                end
		windower.ffxi.run(false)
		if next_route ~= nil and contain_pos(next_route, p) then
		    return  -- 次のルートに重なるのでこのルートは終了
		end
            end
            if p.t ~= nil then
                command.send('input /target '..p.t)
                runner.wait(0.5)
            end
	    if p.a == "f8" then
                push_keys({"f8"})
                runner.wait(1.0)
	    end
            if p.a == "f8touch" or p.a == "opendoor" then
		-- push_keys({"escape", "f8", "enter"})
		-- runner.wait(1.0)
		push_keys({"escape", "f8"})
		longpush_key("enter", 1.0)
            end
            if p.a == "esc" then
                push_keys({"escape"})
                runner.wait(0.5)
            end
            if p.a == "tab" then
                push_keys({"tab"})
                runner.wait(0.5)
            end
            if p.a == "touch" then
		-- push_keys({"enter"})
		-- runner.wait(1.0)
		longpush_key("enter", 1.0)
            end
            if p.a == "rmstatus" then
                push_keys({"escape", "numpad+", "numpad+", "enter"})
                runner.wait(2.0)
            end
            if p.a == "enter" then
		print("ac/move pushkey enter")
		-- push_keys({"enter"})
		-- runner.wait(1.0)
		longpush_key("enter", 1.0)
            end
            if p.a == "wait" then
		print("ac/move wait 1.0")
                runner.wait(1.0)
            end
            if p.a == "up" then
		print("ac/move pushkey up")
                push_keys({"up"})
                runner.wait(1.0)
            end
            if p.a == "down" then
		print("ac/move: pushkey down")
                push_keys({"down"})
                runner.wait(1.0)
            end
        end
    end
    return true
end

function auto_move_to(zone_id, destTable, route_table)
    if destTable[1] == nil then
        if route_table == nil then
	    io_chat.set_next_color(3) -- 赤
            print("not defined zone route", zone_id)
        else
	    io_chat.set_next_color(5) -- 水色
	    io_chat.printf("### route table: (num:%d) zone:%d",
			   utils.table.count_keys(route_table), zone_id)
	    local NGlist = {}
            for dest, route in pairs(route_table) do
		local pos = current_pos()
		local idx = nearest_idx(pos, route)
		local desc = ""
		if route[1] ~= nil and route[1].desc then
		    desc = route[1].desc
		end
		local d = distance(pos, route[idx])
		if d < 64 then
		    io_chat.set_next_color(6) -- 緑
		    io_chat.printf("O %s(%d=>%d) %s", dest, d, idx, desc)
		else
		    local NGstr = string.format("%s(%d)", dest, d)
		    table.insert(NGlist, NGstr)
		end
            end
	    io_chat.set_next_color(3) -- 赤
	    io_chat.print("X "..table.concat(NGlist, '  '))
        end
    else
	if M.auto then
	    print("auto_move_to: 移動中なので起動しない", destTable[1])
	    return
	end
	-- 最後まで走り切ったか。中断・エラーと見分ける
	local completed = false
	-- 呼び出し元 (ac move、自動ルート、テキストへの反応) は一度きりなので、
	-- 売却などでレーンが埋まっていたら空くまで待つ。レーンのジョブの
	-- 中から呼ばれた時は、その場で走る
	local started = runner.start_wait(MOVE_JOB, function()
	    M.auto = true
	    for i, dest in ipairs(destTable) do
		local label = dest
		local reverse
		if dest:sub(1,1) == '-' then
		    dest = dest:sub(2)
		    reverse = true
		else
		    reverse = false
		end
		local route = route_table and route_table[dest]
		if route ~= nil and route[1] ~= nil and route[1].desc then
		    label = label.." - "..route[1].desc
		end
		io_chat.set_next_color(6) -- 緑
		io_chat.print("["..i.."] dest: "..label)
		local next_dest = destTable[i+1]
		_auto_move_to(zone_id, dest, route_table, reverse, next_dest)
	    end
	    completed = true
	end, {
	    on_end = function()
		M.auto = false
		M.battle_paused = false
		-- 中断・エラーの時だけ止める。中断されると move_to の後ろの
		-- run(false) は実行されないので、走りっぱなしになる。
		-- 最後まで走り切った時は触らない。ルート末尾の {} (オートラン)
		-- は「止まらずに走り続ける」の意味で、ゾーン境界を走り抜ける
		-- のに使っている
		if not completed then
		    windower.ffxi.run(false)
		end
	    end,
	})
	if not started then
	    io_chat.warnf("auto_move_to: %s が終わらないので移動しない (%s)",
			  tostring(runner.current()), tostring(destTable[1]))
	end
    end
end
M.auto_move_to = auto_move_to

function _auto_move_to(zone_id, dest, route_table, reverse, next_dest)
    local route = route_table[dest]
    local next_route = route_table[next_dest]
    if route == nil then
	io_chat.set_next_color(3) -- 赤
	io_chat.printf("route dest:%s is not found", dest)
	return
    end
    if reverse == true then
	route = array_reverse(route)
    end
    -- レーンの中で動く (auto_move_to)。中断はレーンがやるので、ここで
    -- 二重起動や世代を見る必要はない
    move_to(route, route_table, next_route, reverse)
end


return M
