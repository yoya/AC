-- シーフ

local M = {}

local role_Melee = require 'role/Melee'
local task = require 'task'
local pstatus = require 'player_status'
local runner = require 'runner'
local command = require 'command'
local control = require 'control'
local io_chat = require 'io/chat'
local ac_ability = require 'ac/ability'
local ac_move = require 'ac/move'
local utils = require 'utils'

local sneak_attack_ws = 'エヴィサレーション'

-- 不意打ち / だまし討ちを WS に乗せるコマンド。位置取りしてから送る
-- (sneak_trick_tick)。以前は確率表に入れていて、TP を見ずに撃っていた
local SA_COMMAND = 'input /ja 不意打ち <me>; wait 1; input /ws '..sneak_attack_ws..' <t>'
local TA_COMMAND = 'input /ja だまし討ち <me>; wait 1; input /ws '..sneak_attack_ws..' <t>'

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

-- 位置取りに使ってよい秒。着けなければ撃たずにやめる
local POSITION_MAX_SEC = 3
-- 目標の点にこれだけ近づいたら着いたとする
local ARRIVE_DIST = 0.5
-- 着けなかった後、次に試すまでの秒 (届かない位置を毎 tick 追わない)
local RETRY_SEC = 10
-- だまし討ちの盾にする味方は、敵からこれ以内。遠いと後ろに回ると WS が届かない
local TA_ALLY_MAX = 4
-- 味方の後ろ、味方からこれだけ離れた所に立つ
local TA_BEHIND = 1.0

local last_try_at = nil

local function dist(a, b)
    local dx = a.x - b.x
    local dy = a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

-- 敵の真後ろの点。敵の向き facing (θ) の前方は (cos θ, -sin θ)。
-- ac/move の turn_to が (dx, dy) を向くのに atan2(dx, dy) - π/2 を
-- 渡しているのと同じ約束 (実機で確かめていない)
local function behind_enemy(mob)
    local k = mob.model_size + 1
    return { x = mob.x - math.cos(mob.facing) * k,
	     y = mob.y + math.sin(mob.facing) * k }
end

-- 敵に一番近い味方の、敵から見て真後ろの点 (敵 - 味方 - 自分 の並び)。
-- 盾にできる味方がいなければ nil
local function behind_ally(mob, me)
    local party = windower.ffxi.get_party()
    if party == nil then
	return nil
    end
    local ally = nil
    local ally_dist = nil
    for i = 1, 5 do
	local member = party["p"..i]
	local m = member and member.mob
	if m ~= nil and m.id ~= me.id and member.hpp > 0 then
	    local d = dist(m, mob)
	    if ally == nil or d < ally_dist then
		ally = m
		ally_dist = d
	    end
	end
    end
    if ally == nil or ally_dist > TA_ALLY_MAX or ally_dist < 0.1 then
	return nil
    end
    local ux = (ally.x - mob.x) / ally_dist
    local uy = (ally.y - mob.y) / ally_dist
    return { x = ally.x + ux * TA_BEHIND, y = ally.y + uy * TA_BEHIND }
end

-- point_of(mob, me) の点へ走り、敵を向いて command を送る。レーンの
-- 中断不可ジョブで動くので、その間 tick の戦闘処理 (敵へ詰める動き) と
-- ぶつからない。
-- ロックオン中は run(dx, dy) で敵に向かう方向にしか走れない (Opacha の計装で、
-- 88 回中 79 回が移動 0、全てロックオン中)。走る間だけロックオンを外し、
-- 撃つ前に戻す。戻すのは元々ロックしていた時だけ (毎回掛けると、タゲが
-- 味方に移った所で固定される不具合を過去に起こしている)
local function position_and_attack(name, mob_index, point_of, cmd)
    local player0 = windower.ffxi.get_player()
    local was_locked = player0 ~= nil and player0.target_locked
    local function relock()
	if was_locked then
	    local p = windower.ffxi.get_player()
	    if p ~= nil and not p.target_locked then
		utils.target_lockon(true)
	    end
	end
    end
    runner.start(name, function()
	if was_locked then
	    utils.target_lockon(false)
	    runner.wait(0.3)  -- 外れるのを待つ
	end
	local deadline = os.clock() + POSITION_MAX_SEC
	local arrived = false
	local point = nil
	-- 計装: 着けない理由を見る為の値 (debug の時に表示する)
	local start_me = windower.ffxi.get_mob_by_target("me")
	local start_dist = nil
	local last_dist = nil
	while os.clock() < deadline do
	    local mob = windower.ffxi.get_mob_by_index(mob_index)
	    local me = windower.ffxi.get_mob_by_target("me")
	    if mob == nil or me == nil or mob.hpp == 0 then
		break
	    end
	    point = point_of(mob, me)  -- 敵も味方も動くので毎回出し直す
	    if point == nil then
		break
	    end
	    local dx = point.x - me.x
	    local dy = point.y - me.y
	    last_dist = math.sqrt(dx * dx + dy * dy)
	    start_dist = start_dist or last_dist
	    if last_dist < ARRIVE_DIST then
		arrived = true
		break
	    end
	    windower.ffxi.run(dx, dy)
	    runner.wait(0.1)
	end
	windower.ffxi.run(false)
	local mob = windower.ffxi.get_mob_by_index(mob_index)
	local me = windower.ffxi.get_mob_by_target("me")
	if control.debug then
	    local player = windower.ffxi.get_player()
	    local moved = (start_me ~= nil and me ~= nil) and dist(start_me, me) or -1
	    io_chat.infof("%s: 目標 (%.1f,%.1f) %s 距離 %.1f→%.1f 移動 %.1f ロック %s",
			  name, point and point.x or 0, point and point.y or 0,
			  arrived and "に着いた" or "に着けないのでやめる",
			  start_dist or -1, last_dist or -1, moved,
			  tostring(player and player.target_locked))
	end
	if not arrived or mob == nil or me == nil then
	    relock()
	    return
	end
	ac_move.turn_to_pos(me.x, me.y, mob.x, mob.y)
	relock()
	runner.wait(0.3)
	command.send(cmd)
	-- JA → wait 1 → WS の構えまで待つ。構えで task も止まる
	runner.wait(2)
    end, {interruptible = false,
	  on_end = function()
	      windower.ffxi.run(false)
	      relock()  -- 途中で中断された時も戻す
	  end})
end

-- TP があって不意打ち / だまし討ちが使える時、位置を取ってから WS に乗せる。
-- 不意打ちは敵の後ろ、だまし討ちは敵に一番近い味方の後ろ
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
    if ac_ability.usable(SA_COMMAND) then
	last_try_at = os.clock()
	position_and_attack("thf sneak", mob.index, behind_enemy, SA_COMMAND)
    elseif ac_ability.usable(TA_COMMAND) and behind_ally(mob, me) ~= nil then
	last_try_at = os.clock()
	position_and_attack("thf trick", mob.index, behind_ally, TA_COMMAND)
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

return M
