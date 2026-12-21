-- シーフ

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { "絶対回避", "ラーセニー" }

local role_Melee = require 'role/Melee'
local task = require 'task'
local pstatus = require 'player_status'
local runner = require 'runner'
local command = require 'command'
local control = require 'control'
local io_chat = require 'io/chat'
local ac_ability = require 'ac/ability'
local keyboard = require 'keyboard'
local role = require 'role'
local utils = require 'utils'

local sneak_attack_ws = 'エヴィサレーション'

-- 不意打ち / だまし討ち。位置取りしてから使い、効果 (バフ) が付いたのを
-- 見てから WS を撃つ (sneak_trick_tick)。以前は「JA; wait 1; WS」の 1 本の
-- コマンドを確率表に入れていたが、位置取りの後に送ると WS の部分が
-- 実行されない事が多かった (94 回中 89 回)
local SA_COMMAND = 'input /ja 不意打ち <me>'
local TA_COMMAND = 'input /ja だまし討ち <me>'
local SA_STATUS = 65  -- res/buffs.lua [65] 不意打ち
local TA_STATUS = 87  -- res/buffs.lua [87] だまし討ち
local WS_COMMAND = 'input /ws '..sneak_attack_ws..' <t>'
-- JA を送ってから効果が付くまで待つ上限
local JA_EFFECT_WAIT_SEC = 2
-- WS を送ってから構えが来るまで待つ上限。来なければ 1 回だけ送り直す
local WS_START_WAIT_SEC = 1

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    { 10, 300, 'input /ja ぬすむ <t>', 0 },
    { 10, 300, 'input /ja かすめとる <t>', 0 },
    { 50, 180, 'input /ja フェイント <me>', 0 },
    { 50, 300, 'input /ja コンスピレーター <me>', 0 },
    { 10, 180, 'input /ja まどわす <t>', 0 },
    -- 不意打ち / だまし討ちは sneak_trick_tick が位置取りしてから使う
}

M.sub_job_prob_table = {
    { 10, 300, 'input /ja ぬすむ <t>', 0 },
    -- 不意打ち / だまし討ちは sneak_trick_tick が位置取りしてから使う
    { 10, 300, 'input /ja かすめとる <t>', 0 },
}

-- 位置取りに使ってよい秒。そろわなければ撃たずにやめる。
-- 4 秒では、敵の正面側から始めた時に回り切れない事があった (52 回中 10 回)
local POSITION_MAX_SEC = 6
-- 敵を中心にした角度が、目標とこれ以内ならそろったとする
local ANGLE_TOL = math.rad(25)
-- 左右に回る時、1 回に押す秒
local STRAFE_STEP = 0.25
-- だまし討ちで下がる時、1 回に押す秒
local BACK_STEP = 0.2
-- そろわなかった後、次に試すまでの秒 (届かない位置を毎 tick 追わない)
local RETRY_SEC = 10
-- だまし討ちの盾にする味方は、敵からこれ以内。遠いと後ろに下がると WS が届かない
local TA_ALLY_MAX = 4
-- 味方より、敵からこれだけ遠くに立つ
local TA_BEHIND = 1.0
-- だまし討ちの盾には、なるべくパーティのタンク役を選ぶ (敵の正面に
-- 居続けるので並びが崩れにくい)。role.party_tank を参照

local last_try_at = nil

local function dist(a, b)
    local dx = a.x - b.x
    local dy = a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

-- (-π, π] に直す
local function norm_angle(a)
    while a > math.pi do a = a - 2 * math.pi end
    while a <= -math.pi do a = a + 2 * math.pi end
    return a
end

-- 敵を中心に見た、p の方向の角度
local function angle_around(mob, p)
    return math.atan2(p.y - mob.y, p.x - mob.x)
end

-- だまし討ちの盾にする味方 (自分以外、敵から TA_ALLY_MAX 以内)。パーティの
-- タンク役 (role.party_tank: RUN / PLD / NIN、いなければ敵のターゲットを
-- 引き受けている時間が一番長い人) がいればその人、いなければ敵に一番近い人。
-- 見つからなければ nil
local function shield_ally(mob, me)
    local tank = role.party_tank()
    if tank ~= nil and tank.mob.id ~= me.id then
	local d = dist(tank.mob, mob)
	if d <= TA_ALLY_MAX then
	    return { mob = tank.mob, dist = d, job = tank.job, by = tank.by }
	end
    end
    local party = windower.ffxi.get_party()
    if party == nil then
	return nil
    end
    local best = nil
    for i = 1, 5 do
	local member = party["p"..i]
	local m = member and member.mob
	if m ~= nil and m.id ~= me.id and member.hpp > 0 then
	    local d = dist(m, mob)
	    if d <= TA_ALLY_MAX and (best == nil or d < best.dist) then
		best = { mob = m, dist = d, by = "近い" }
	    end
	end
    end
    return best
end

-- 不意打ちの目標: 敵の真後ろの角度。敵の向き facing (θ) の前方は
-- (cos θ, -sin θ) (ac/move の turn_to が (dx, dy) を向くのに
-- atan2(dx, dy) - π/2 を渡しているのと同じ約束。実機で確かめていない)。
-- 後ろはその逆向き
local function sneak_goal(mob)
    return { angle = math.atan2(math.sin(mob.facing), -math.cos(mob.facing)) }
end

-- 敵がこちらを向いている (狙われている) とみなす、敵の正面と自分の方向の差
local FACING_ME_TOL = math.rad(45)
local facing_me_noted_at = nil  -- debug の表示を間引く

-- 敵がこちらを向いているか。向いていると、回り込んでも敵が向き直るので
-- 後ろに回れない (不意打ちの位置取りの失敗の多くがこれ)
local function enemy_facing_me(mob, me)
    local front = math.atan2(-math.sin(mob.facing), math.cos(mob.facing))
    return math.abs(norm_angle(angle_around(mob, me) - front)) < FACING_ME_TOL
end

-- だまし討ちの目標: 敵に一番近い味方と同じ角度で、味方より遠く
-- (敵 - 味方 - 自分 の並び)。盾にできる味方がいなければ nil
local function trick_goal(mob, me)
    local ally = shield_ally(mob, me)
    if ally == nil then
	return nil
    end
    return { angle = angle_around(mob, ally.mob), min_dist = ally.dist + TA_BEHIND,
	     ally = string.format("%s(%s,%s)", ally.mob.name, tostring(ally.job),
				  ally.by) }
end

-- ロックオンしたまま左右に動いて敵の周りを回り、goal_of(mob, me) の角度に
-- そろえる。だまし討ちは、そろった後に後ろに下がって味方より遠くに立つ。
-- そろったら command を送る。
-- ロックオン中の左右移動は、敵を向いたまま敵の周りを回る。左右どちらが
-- 近道かは、押してみて角度の差が縮まるかで決める (座標の向きの約束を
-- 確かめていないので)。
-- レーンの中断不可ジョブで動くので、その間 tick の戦闘処理 (敵へ詰める動き)
-- とぶつからない
local function has_buff(status)
    local p = windower.ffxi.get_player()
    return p ~= nil and utils.table.contains(p.buffs or {}, status)
end

local function position_and_attack(name, mob_index, goal_of, cmd, status)
    local player0 = windower.ffxi.get_player()
    local was_locked = player0 ~= nil and player0.target_locked
    local function restore_lock()
	-- 回る為にこちらで掛けたロックオンだけ外す
	if not was_locked then
	    local p = windower.ffxi.get_player()
	    if p ~= nil and p.target_locked then
		utils.target_lockon(false)
	    end
	end
    end
    runner.start(name, function()
	if not was_locked then
	    utils.target_lockon(true)
	    runner.wait(0.3)  -- 掛かるのを待つ
	end
	local deadline = os.clock() + POSITION_MAX_SEC
	local key = "d"
	local prev_abs = nil
	local start_diff = nil
	local diff = nil
	local angle_ok = false
	local dist_ok = false
	local goal = nil
	-- 1) 左右に回って角度をそろえる
	while os.clock() < deadline do
	    local mob = windower.ffxi.get_mob_by_index(mob_index)
	    local me = windower.ffxi.get_mob_by_target("me")
	    if mob == nil or me == nil or mob.hpp == 0 then
		break
	    end
	    goal = goal_of(mob, me)  -- 敵も味方も動くので毎回出し直す
	    if goal == nil then
		break
	    end
	    diff = norm_angle(goal.angle - angle_around(mob, me))
	    start_diff = start_diff or diff
	    if math.abs(diff) < ANGLE_TOL then
		angle_ok = true
		break
	    end
	    -- 前回より離れたら逆へ回る (最初の向き違い、または行き過ぎ)
	    if prev_abs ~= nil and math.abs(diff) > prev_abs + 0.05 then
		key = (key == "d") and "a" or "d"
	    end
	    prev_abs = math.abs(diff)
	    keyboard.longpush_key(key, STRAFE_STEP)
	end
	-- 2) だまし討ち: 味方より遠くへ下がる
	if angle_ok and goal ~= nil and goal.min_dist ~= nil then
	    while os.clock() < deadline do
		local mob = windower.ffxi.get_mob_by_index(mob_index)
		local me = windower.ffxi.get_mob_by_target("me")
		if mob == nil or me == nil then
		    break
		end
		if dist(me, mob) >= goal.min_dist then
		    dist_ok = true
		    break
		end
		keyboard.longpush_key("s", BACK_STEP)
	    end
	else
	    dist_ok = angle_ok
	end
	local arrived = angle_ok and dist_ok
	if control.debug then
	    local mob = windower.ffxi.get_mob_by_index(mob_index)
	    local me = windower.ffxi.get_mob_by_target("me")
	    local player = windower.ffxi.get_player()
	    io_chat.infof("%s: %s 角度の差 %.0f°→%.0f° 敵との距離 %.1f%s キー %s ロック %s",
			  name, arrived and "そろった" or "そろわないのでやめる",
			  math.deg(start_diff or 0), math.deg(diff or 0),
			  (mob ~= nil and me ~= nil) and dist(mob, me) or -1,
			  (goal ~= nil and goal.min_dist ~= nil)
			      and string.format(" (要 %.1f 以上、盾 %s)", goal.min_dist,
						goal.ally) or "",
			  key, tostring(player and player.target_locked))
	end
	if arrived then
	    command.send(cmd)
	    -- 効果が付いたらすぐ WS。通常攻撃が先に当たると効果が消える
	    local got = runner.wait_until(function() return has_buff(status) end,
					  JA_EFFECT_WAIT_SEC)
	    local player = windower.ffxi.get_player()
	    local tp = player and player.vitals.tp or 0
	    local sent = 0
	    local started = false
	    -- JA の直後は WS の入力が受け付けられず、構えもエラーも出ない事がある
	    -- (41 回中 6 回)。構えが来なくて効果も TP も残っていれば 1 回だけ送り直す
	    while got and sent < 2 do
		player = windower.ffxi.get_player()
		tp = player and player.vitals.tp or 0
		if tp < 1000 or not has_buff(status) then
		    break
		end
		local sent_at = os.clock()
		command.send(WS_COMMAND)
		sent = sent + 1
		started = runner.wait_until(function()
		    return task.last_ws_start_at ~= nil and task.last_ws_start_at >= sent_at
		end, WS_START_WAIT_SEC)
		if started then
		    break
		end
	    end
	    if control.debug then
		io_chat.infof("%s: 効果 %s TP %d WS 送信 %d 回 構え %s", name,
			      got and "付いた" or "付かない", tp, sent,
			      started and "来た" or "来ない")
	    end
	end
	restore_lock()
    end, {interruptible = false,
	  on_end = function()
	      restore_lock()  -- 途中で中断された時も戻す
	  end})
end

-- TP があって不意打ち / だまし討ちが使える時、位置を取ってから WS に乗せる。
-- 不意打ちは敵の後ろ、だまし討ちは敵に一番近い味方の後ろ
-- ウィルム系の竜には後ろへ回り込まない。後ろにいるとスパイクフレイルを
-- 受け、ドメインベーションの竜は後ろから殴ると強制ワープされる事もある。
-- 敵の種類はゲームから取れないので、外見の
-- モデル ID (mob.models[1]) で見分ける。モデル ID が分かっている竜は
-- DRAGON_MODELS に入れる。まだ分からない分は名前で見分け、見分けた竜の
-- モデル ID を覚えて、同じ外見の敵も竜として扱う (ac debug on でログに出す
-- ので、それを DRAGON_MODELS に足していく)
local DRAGON_MODELS = {}
-- FF11用語辞典「ウィルム」(https://wiki.ffo.jp/html/1927.html) の
-- ウィルム族一覧から。味方 NPC の Odzmanouk (カンパニエ) は除く。
-- 取り巻きの Azi Dahaka's Dragon はウィルム族ではないので入れない
local DRAGON_NAMES = {
    "Fafnir", "Nidhogg", "Hidhaegg",              -- 龍のねぐら, ウォンテッド
    "Jormungand", "Tiamat", "Vrtra", "Ouryu",     -- 三竜, 帝龍
    "Jormeander",                                 -- 災厄の真龍バトル
    "Ildebrann", "Wyrm", "Cynoprosopi", "Tolimi Wyrm",
    "Naul", "Cuelebre", "Smok", "Dragua", "Isgebind", "Azdaja",  -- アビセア
    "Lofty Wyrm", "Gudjewg",                      -- レギオン
    "Azi Dahaka", "Naga Raja", "Quetzalcoatl", "Mireu",  -- ドメインベーション
    "Yilan's Dragon", "Kouryu",                   -- ギアスフェット
}
local DRAGON_WORDS = { "Wyrm" }  -- 名前にこれを含む敵もウィルム系

local function model_id(mob)
    return type(mob.models) == "table" and mob.models[1] or nil
end

local function is_dragon(mob)
    local model = model_id(mob)
    if model ~= nil and DRAGON_MODELS[model] then
	return true
    end
    local dragon = utils.table.contains(DRAGON_NAMES, mob.name)
    for _, w in ipairs(DRAGON_WORDS) do
	if not dragon and string.find(mob.name, w, 1, true) then
	    dragon = true
	end
    end
    if dragon and model ~= nil then
	DRAGON_MODELS[model] = true
	if control.debug then
	    io_chat.infof("竜のモデル ID: %s = %d", mob.name, model)
	end
    end
    return dragon
end

local function sneak_trick_tick(player)
    if player.status ~= pstatus.ENGAGED or player.vitals.tp < 1000 then
	return
    end
    if runner.busy() or task.busy() then
	return
    end
    if last_try_at ~= nil and os.clock() - last_try_at < RETRY_SEC then
	return
    end
    local mob = windower.ffxi.get_mob_by_target("t")
    local me = windower.ffxi.get_mob_by_target("me")
    if mob == nil or me == nil or not mob.valid_target or mob.hpp == 0 then
	return
    end
    -- 竜には回り込まない
    if is_dragon(mob) then
	return
    end
    local sneak_ok = ac_ability.usable(SA_COMMAND)
    if sneak_ok and enemy_facing_me(mob, me) then
	-- 狙われている間は後ろに回れない。だまし討ちが使えればそちらにする
	sneak_ok = false
	if control.debug and (facing_me_noted_at == nil or
			      os.clock() - facing_me_noted_at > RETRY_SEC) then
	    facing_me_noted_at = os.clock()
	    io_chat.info("thf sneak: 敵がこちらを向いているので不意打ちはしない")
	end
    end
    if sneak_ok then
	last_try_at = os.clock()
	position_and_attack("thf sneak", mob.index, sneak_goal, SA_COMMAND, SA_STATUS)
    elseif ac_ability.usable(TA_COMMAND) and trick_goal(mob, me) ~= nil then
	last_try_at = os.clock()
	position_and_attack("thf trick", mob.index, trick_goal, TA_COMMAND, TA_STATUS)
    end
end

-- サポ THF でも使う
function M.sub_tick(player)
    sneak_trick_tick(player)
end

function M.main_tick(player)
    sneak_trick_tick(player)
    if player.status == pstatus.ENGAGED then
	if 1 < player.vitals.hp and player.vitals.hp < 300 then
	    local c = "input /ja 絶対回避 <me>"
	    task.set_task_simple(c, 0, 2)
	end
    end
    if role_Melee.main_tick ~= nil then
	role_Melee.main_tick(player)
    end
end

M.attack_equip = {
    main = {
	21575, -- ガンドリング
	21565, -- トーレット
    },
    sub = {
	21565, -- トーレット
	21585, -- クレパスクラナイフ
    },
    head = {
	23425, -- ＳＫボンネット+3
	23090, -- ＳＫボンネット+2
	23732, -- マリグナスシャポー (被ダメ-6%)
	25614, -- アデマボンネット+1
	24270, -- 無の面
	25642, -- ヘルクリアヘルム
    },
    body = {
	25786, -- アシェーラハーネス
	23733, -- マリグナスタバード
	25791, -- メガナダクウィリ+2
	25718, -- ヘルクリアベスト
	23768, -- ニャメメイル
    },
    legs = {
	23626, -- ＳＫキュロット+3"
	23291, -- ＳＫキュロット+2
	25887, -- ムンムケックス+2
	25975, -- トゥルムレギンス+1
    },
    feet = {
	23693, -- ＳＫプーレーヌ+3
	23358, -- ＳＫプーレーヌ+2
	25954, -- ムンムゲマッシュ+2
    },
    left_ring = {
	26229, -- レコリング
	10772, -- ペトロフリング
	26190, -- 月光の指輪
	26189, -- 月明の指輪
	26212, -- ムンムリング
	26182, -- シーリチリング+1
    },
    right_ring = {
	26186, -- イラブラットリング
	26175, -- ヘタイロイリング
	26212, -- ムンムリング
	15543, -- ラジャスリング
	26173, -- アペートリング
	26182, -- シーリチリング+1
	28575, -- チョージバンド -- 攻+14
	28566, -- ングルベリング -- 攻+10
	26181, -- シーリチリング
    },
}

M.chaos_equip = {
    main = {
	21590,-- ンプガンドリング D137
	21589,-- ンプガンドリング D130
	21588,-- ンプガンドリング D124
	21587,-- ンプガンドリング D117
    },
}

function M.incoming_text_handler(text)
    --if string.contains(text, "インビンシブル") ~= false then
    --end
end

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 10, 300, 'input /ja ぶんどる <t>', 0 },
    { 50, 60, 'input /ja アサシンチャージ <me>', 0 },
})

return M
