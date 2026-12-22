-- 戦闘関連。特に釣り

local M = {}

local command = require 'command'
local runner = require 'runner'
local utils = require 'utils'
local control = require 'control'
local keyboard = require 'keyboard'
local push_keys = keyboard.push_keys

local ac_equip = require 'ac/equip'
local incoming_text = require 'incoming/text'
local acjob = require 'job'
local io_chat = require 'io/chat'
local acmob = require 'mob'
local ac_target = require 'ac/target'
local pstatus = require 'player_status'
local role = require 'role'
local task = require 'task'

-- 戦闘スタイル

M.BATTLE_MELEE = 1 -- 物理攻撃
M.BATTLE_MAGIC = 2 -- 物理攻撃
M.BATTLE_RANGE = 3 -- 矢弾攻撃

M.battle_type = M.BATTLE_MELEE

function M.set_battle_type(battle_type)
    M.battle_type = battle_type
end

M.battle_table = {
    [M.BATTLE_MELEE]   = require 'battle/melee',   -- 近接
}
for _, obj in pairs(M.battle_table) do obj.parent = M end

M.orig_equip_right_ring_item_id = nil
M.incoming_text_listener_id = nil

function M.start()
    -- print("battle start")
    -- 戦闘用装備に着替える
    -- right_ring = 14
    local slot = 14
    local item_id = M.orig_equip_right_ring_item_id
    -- ワープの待ち中は指輪を替えない (付けたデジョンリングが外れる)
    if item_id ~= nil and not ac_equip.warp_waiting() then
	ac_equip.equip_item(slot, item_id)
    end
    acjob.battle_start()
    if M.incoming_text_listener_id ~= nil then
	incoming_text.remove_listener(M.incoming_text_listener_id)
	M.incoming_text_listener_id = nil
    end
    M.incoming_text_listener_id = incoming_text.add_listener("", M.incoming_text_handler)
end

function M.finish()
    if M.incoming_text_listener_id ~= nil then
	incoming_text.remove_listener(M.incoming_text_listener_id)
	M.incoming_text_listener_id = nil
    end
    -- print("battle finish")
    -- 次に戦う予定がない(attack off でリンクする敵もいない)場合、
    -- 移動装備に着替える
    -- ワープの待ち中は指輪を替えない。今の指輪が待ちの間に付けた物で、
    -- 元の指輪として覚えてしまうのも避ける
    if ac_equip.warp_waiting() then
	return
    end
    -- right_ring = 14
    local slot_name = "right_ring"
    local orig_item_id = ac_equip.equip_item_by_slot_name(slot_name)
    if orig_item_id ~= nil then
	M.orig_equip_right_ring_item_id = orig_item_id
    end
    local item_id = 27590  -- シュネデックリング
    local slot = 14
    ac_equip.equip_item(slot, item_id)
end

function M.tick(player, me)
    -- print("battle.tick")
    local mob = windower.ffxi.get_mob_by_target("t")
    -- ロックオンしていないと、交戦中でもタゲが外れたり隣の味方へ移ったりする。
    -- そのまま attack off にすると「待機 → 敵を掴み直す → 交戦」を繰り返して
    -- 落ち着かない。今殴っている敵 (bt) が居るならタゲを戻すだけにする
    if mob == nil or mob.name == player.name or
	mob.in_party or mob.in_alliance then
	local bt = windower.ffxi.get_mob_by_target("bt")
	if bt ~= nil and acmob.is_mob_attackable(bt) then
	    ac_target.want(bt)
	    return  -- 次の tick から普通に戦う
	end
    end
    if mob == nil then return end
    -- mob.distance は距離の2乗。素で比べると 10 より遠い敵で戦闘終了になり、
    -- 遠くの敵に向かう間ずっと attack off と on を繰り返す
    if mob.name == player.name or math.sqrt(mob.distance) > 100 or
	mob.in_party or mob.in_alliance then
	-- 稀に自分をタゲる事があるので、その時は一旦戦闘終了
	-- 敵と距離がありすぎる時も何かおかしいので戦闘終了
	-- パーティメンバーも戦ってたらやめる
	command.send('input /attack off')
	return  -- やめた直後に melee.tick が /attack <t> を打ち直さないように
    end
    local battle_object = M.battle_table[M.battle_type]
    if battle_object ~= nil then
        if battle_object.tick ~= nil then
            battle_object.tick(player, me, mob)
        end
    end
end

-- 殴ってきた敵。auto でない時の反撃 (control.reactive) に使う
local attacker_id = nil
local attacked_time = 0
-- 殴られてからこの秒数を過ぎたら反撃しない
local REACTIVE_SEC = 5

function M.on_attacked(actor_id)
    attacker_id = actor_id
    attacked_time = os.time()
end

-- 移動中 (ac move) に、PT が戦っている敵 (claim が PT/アライアンス) と交戦する。
-- /attack を撃ったら true。届かない遠くの敵は見送る (PT の戦闘が終わるまで ac/move が待つ)
local PARTY_FIGHT_RANGE = 25
function M.party_fight_tick(player)
    if player.status ~= pstatus.IDLE then
	return false
    end
    local mob = acmob.search_nearest_mob(nil, { linked_only = true, fightable = true,
						 range = PARTY_FIGHT_RANGE })
    if mob == nil then
	return false
    end
    local t = windower.ffxi.get_mob_by_target("t")
    if t ~= nil and t.id ~= mob.id and acmob.is_mob_attackable(t) then
	return false  -- 別の敵を掴んでいる。そちらは reactive_tick に任せる
    end
    if not ac_target.want(mob) or not ac_target.send_attack('input /attack <t>', mob) then
	return false
    end
    if control.debug then
	io_chat.info("PT の敵と交戦: "..mob.name)
    end
    return true
end

-- 移動を止めている間、PT を殴っている敵と交戦する。reactive_tick は殴られる
-- 度に 1 回しか試さず、<t> が別のものを指していると見送るので、こちらで
-- 交戦が成立するまで試し直す。/attack を撃ったら true
local ATTACKER_SEC = 10
local ATTACK_DEFER_SEC = 2
local function attacker_fight_tick(player)
    if not control.reactive or player.status ~= pstatus.IDLE then
	return false
    end
    local mob = role.party_attacker(ATTACKER_SEC)
    if mob == nil or math.sqrt(mob.distance) > PARTY_FIGHT_RANGE or
	(not task.busy() and ac_target.attack_pending(mob)) then
	return false
    end
    -- 強化を唱え続けていると busy が明けず、/attack を送る隙が無い。
    -- 交戦するまで次のタスクを待たせる
    task.defer(ATTACK_DEFER_SEC)
    if task.busy() then
	return false
    end
    if not ac_target.want(mob) or not ac_target.send_attack('input /attack <t>', mob) then
	return false
    end
    if control.debug then
	io_chat.info("絡んできた敵と交戦: "..mob.name)
    end
    return true
end

-- 移動中 (ac move) の交戦。/attack を撃ったら true。
-- paused: 絡まれて移動を止めているか (ac/move の battle_paused)。走っている間は、
-- NPC を触る処理の <t> を奪わないよう attacker_fight_tick を使わない
function M.move_fight_tick(player, paused)
    return M.reactive_tick(player) or
	(paused and attacker_fight_tick(player)) or
	M.party_fight_tick(player)
end

-- auto でない時、殴ってきた敵と交戦する。/attack を撃ったら true
function M.reactive_tick(player)
    if attacker_id == nil then
	return false
    end
    local id = attacker_id
    -- 試すのは1回だけ。掴めなくても、次に殴られた時にまた来る
    attacker_id = nil
    -- 反撃しなかった理由 (ac debug on の時だけ出す)
    local function skip(reason, mob)
	if control.debug then
	    io_chat.printf("反撃しない: %s (%s)", reason, mob ~= nil and mob.name or tostring(id))
	end
	return false
    end
    if not control.reactive then
	return skip("reactive off")
    end
    if player.status ~= pstatus.IDLE then
	-- 交戦中は毎回ここに来るので出さない
	if player.status == pstatus.ENGAGED then
	    return false
	end
	return skip("status="..tostring(player.status))
    end
    if os.time() - attacked_time > REACTIVE_SEC then
	return skip("攻撃から"..REACTIVE_SEC.."秒過ぎた")
    end
    local mob = windower.ffxi.get_mob_by_id(id)
    if not acmob.is_mob_attackable(mob) then
	return skip("攻撃できない相手", mob)
    end
    -- mob.distance は距離の2乗
    if math.sqrt(mob.distance) > control.enemy_range then
	return skip(string.format("遠い %.1f > %d", math.sqrt(mob.distance), control.enemy_range), mob)
    end
    -- 手で別のものを <t> に合わせている時は、その操作を邪魔しない
    local t = windower.ffxi.get_mob_by_target("t")
    if t ~= nil and t.id ~= mob.id then
	return skip("<t> が別 ("..tostring(t.name)..")", mob)
    end
    if not ac_target.want(mob) then
	return skip("掴めない", mob)
    end
    -- 詠唱中などで送れなければ反撃しない。次に殴られた時にまた来る
    if not ac_target.send_attack('input /attack <t>', mob) then
	return skip("/attack を送れない", mob)
    end
    if control.debug then
	io_chat.info("反撃: "..mob.name)
    end
    return true
end

-- 「姿が見えない」で最後に後ろに下がった時刻
local back_off_time = 0

function M.incoming_text_handler(text)
    if not control.auto then
	return
    end
    if string.contains(text, "コマンドが実行できない") and
	control.enemy_space == control.ENEMY_SPACE_NEAR then
	-- 「遠くにいるため」は battle/melee が tick の詰める処理で近づく
	if string.contains(text, "近づかないとコマンドが") then
	    if control.debug then
		io_chat.info("前に詰める")
	    end
	    keyboard.longpush_key("w", 3.0)  -- 前に詰める
	    push_keys({"a"})  -- 少し左にずらす
	elseif string.contains(text, "姿が見えないためコマンドが") then
	    -- コマンドのたびに出るので、続けて下がり過ぎないようにする
	    local now = os.clock()
	    if now - back_off_time < 3 then
		return
	    end
	    back_off_time = now
	    if control.debug then
		-- 近すぎるのが原因か、どの距離で出るかを見る
		local t = windower.ffxi.get_mob_by_target("t")
		if t ~= nil then
		    io_chat.infof("後ろに下がる %s dist:%.2f model_size:%.2f",
				  t.name, math.sqrt(t.distance), t.model_size)
		else
		    io_chat.info("後ろに下がる")
		end
	    end
	    -- ロックオンで敵に向き直り、向きを保って下がる。
	    -- 下がり過ぎると melee が詰め直して往復する
	    -- テキストのハンドラから直接キーを送ると、tick やレーンの処理と
	    -- ぶつかる。レーンの中断可ジョブにする。埋まっていれば下がらない
	    -- (すぐに古くなる反応なので待たない)。
	    -- 優先度は自動移動と同じ MIDDLE。HIGH だと ac move の途中で
	    -- 絡まれた時に移動を中断して、その場で止まってしまう
	    runner.start("back off", function()
		utils.target_lockon(true)
		runner.wait(0.2)
		keyboard.longpush_key("s", 0.5)
	    end, {priority = runner.PRIORITY_MIDDLE})
	end
    elseif string.contains(text, "の詠唱は中断された") then
	if control.debug then
	    io_chat.warn("詠唱の中断を検知")
	end
    elseif string.contains(text, "魔法を唱えることができない") then
	if control.debug then
	    io_chat.warn("魔法 詠唱の失敗を検知")
	end
    elseif string.contains(text, "の命のカウントダウン") then
	command.send('input /item 聖水 <me> ; wait 1 ; input /item 聖水 <me>')
    elseif string.contains(text, "ターゲット選択中は使用できません。") then
	push_keys({"escape"})  -- ターゲットを外す
    end
    M.incoming_text_handler_childlen(text)
end

function M.incoming_text_handler_childlen(text)
    local battle_obj = M.battle_table[M.battle_type]
    if battle_obj ~= nil then
	local handler = battle_obj.incoming_text_handler
	if handler ~= nil then
	    handler(text)
	end
    end
end

return M

