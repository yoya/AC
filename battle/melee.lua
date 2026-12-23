local M = {}

local utils = require 'utils'
local control = require 'control'
local command = require 'command'

local io_chat = require 'io/chat'
local ac_target = require 'ac/target'

local acinspect = require 'inspect'
local actask = require 'task'

local acmob = require 'mob'
local get_mob_position = acmob.get_mob_position

-- 敵から離れているか。M.tick 内の return で true のまま次の tick へ持ち越す
local is_far = false

-- 「遠くにいるため、コマンドが実行できない」が出た後、この時刻 (os.clock)
-- までは間合いの判定によらず敵へ走る。こちらの距離の見積もり (dist /
-- model_size) では足りていても、ゲームは遠いと言う事がある。
-- メッセージはコマンドのたびに出るので、届かない間は延び続ける
local approach_until = 0
local APPROACH_ON_FAR_SEC = 1.0

local acprob = require 'prob'
local send_command_prob = acprob.send_command_prob
local get_send_command_prob_table = acprob.get_send_command_prob_table

local ac_move = require 'ac/move'
local turn_to_target = ac_move.turn_to_target

local ac_party = require 'ac/party'
local iam_leader = ac_party.iam_leader

local pull = require 'pull'
local job_BRD = require 'job/BRD'
local pstatus = require 'player_status'

M.so_long_to_get_fight_count = 0

--- 戦闘モードだけどタゲが外れる(稀に発生)。
--- もしくは殴れる距離なのに敵が赤字に変わらない。
--- 続くようなら一旦諦める。戦闘を続けられるなら true。
local function tick_keep_fighting(mob)
    if mob ~= nil and
	not (mob.distance < (mob.model_scale * 1.5) and mob.status == pstatus.IDLE) then
	M.so_long_to_get_fight_count = 0
	return true
    end
    if control.debug then
	io_chat.printf("M.so_long_to_get_fight_count:%d/7",
		       M.so_long_to_get_fight_count)
    end
    if M.so_long_to_get_fight_count < 7 then
	M.so_long_to_get_fight_count = M.so_long_to_get_fight_count  + 1
    else
	command.send('input /attack off')  -- 一旦諦める
	io_chat.noticef("M.so_long_to_get_fight_count:%d/7",
			M.so_long_to_get_fight_count)
	M.so_long_to_get_fight_count = 0
    end
    return false
end

--- 中断してでも優先する敵が居たら、そちらに切り替える。
local function tick_switch_to_prefer_mob(mob)
    local condition = {
	range = control.enemy_range,
	prefer_mobs = acmob.more_attractive_enemy_list,
	name_match = control.enemy_filter,
    }
    local prefer_mob = acmob.search_nearest_mob(pull.base_pos, condition)
    if utils.table.contains(acmob.more_attractive_enemy_list, mob.name) or
	prefer_mob == nil or mob.name == prefer_mob.name then
	return
    end
    if iam_leader() then
	if ac_target.want(prefer_mob) then
	    ac_target.send_attack('input /attack <t>', prefer_mob)
	end
    else
	--- 実リーダーが戦闘している敵に切り替える (p1 スロットとは限らない)
	local leader = ac_party.leader_mob()
	if leader ~= nil then
	    command.send('input /assist '..leader.name)
	end
    end
end

--- 敵とどれだけ間合いを空けるか。
local function tick_get_enemy_space()
    if control.enemy_space == control.ENEMY_SPACE_NEAR then
	return 2
    elseif control.enemy_space ==  control.ENEMY_SPACE_MAGIC then
	return 4
    elseif control.enemy_space ==  control.ENEMY_SPACE_MANUAL then
	return 99999
    elseif control.enemy_space == control.ENEMY_SPACE_RANGE or
	control.enemy_space == control.ENEMY_SPACE_ROLE then
	-- 未実装。control.lua の TODO 通り、遠隔は遠隔の、魔法使いは魔法の
	-- 間合いを取りたいが、まだ NEAR 相当で動く
	return 1
    end
    return 1
end

--- 敵との間合いを詰める。まだ移動中(この tick はここで終わり)なら true。
local function tick_approach_enemy(player, mob, dx, dy, dist)
    local enemy_space = tick_get_enemy_space()
    -- ENEMY_SPACE_MANUAL (99999) の時は動かない
    if os.clock() < approach_until and enemy_space < 99999 then
	ac_move.want_run(dx, dy)
	return true
    end
    -- リーダーだけが詰めていた。フォロワーは role/Follower が近接の間合いまで
    -- 運んでから交戦していたので、それで足りていた。今は掴めた時点で交戦する
    -- (参戦を 1〜2 tick 早める) ので、遠いまま交戦した分をここで詰める。
    -- ENEMY_SPACE_MANUAL の時は enemy_space が 99999 なので、今まで通り動かない
    if dist > enemy_space then
	is_far = true
    end
    if is_far then
        --　戦闘中でないときは、WSやMAを自粛。フェイスが動かないので。
        if dist / mob.model_size > enemy_space or player.status == pstatus.IDLE then
            ac_move.want_run(dx, dy)
            -- 向きが悪くて戦闘が開始しない問題への対策
            -- command.send('setkey numpad5 down; wait 0.05; setkey numpad5 up')
            return true
        elseif iam_leader() and not control.calm then
            -- 横ずれは「向きが悪くて戦闘が開始しない」時の揺さぶり。
            -- この分岐は着いた後もほぼ毎 tick 通る (確率の合計が 1000 を
            -- 超えていて必ず 1 つ撃つ) ので、フォロワーにやらせると
            -- 敵の周りで左右に動き続けて落ち着かない
	    send_command_prob({
                { 150, 0, 'setkey a down; wait 0.05; setkey a up', 0 }, -- 左
                { 150, 0, 'setkey d down; wait 0.05; setkey d up', 0 }, -- 右
                { 150, 0, 'setkey a down; wait 0.1; setkey a up', 0 },
                { 150, 0, 'setkey d down; wait 0.1; setkey d up', 0 },
                { 200, 0, 'setkey a down; wait 0.15; setkey a up', 0 },
                { 200, 0, 'setkey d down; wait 0.15; setkey d up', 0 },
                { 200, 0, 'setkey a down; wait 0.2; setkey a up', 0 },
                { 200, 0, 'setkey d down; wait 0.2; setkey d up', 0 },
                { 300, 0, 'setkey a down; wait 0.25; setkey a up', 0 },
                { 300, 0, 'setkey d down; wait 0.25; setkey d up', 0 },
                { 500, 0, 'setkey s down; wait 0.01; setkey s up', 0 }, -- 後ろ
         }, 1.0)
	    --- 一回だけなので 1 を入れる。
	else
	    ac_move.want_stop()
        end
    end
    --- 止まって戦闘開始
    is_far = false
    ac_move.want_stop()
    return false
end

--- WS を撃つ TP に達しているか。
local function tick_want_ws(player, mob)
    --- PLD はタゲ取り.RNG はエヴィ用。"BLM", "SMN", "SCH"はミルキル
    -- local tp100_jobs = {-"RNG", "BLM", "SMN", "SCH"}
    local tp100_jobs = {}
    --- WAR はスチサイ用。DNC はダンス用？
    local tp_jobs = {"DNC"}
--    local tp_min = 1200
--    local tp_max = 1500
    local tp_min = 2000
    local tp_max = 2500
    if utils.table.contains(tp100_jobs, player.main_job) then
        tp_min = 1050
        tp_max = 1150
    elseif utils.table.contains(tp_jobs, player.main_job) then
        tp_min = 2000
        tp_max = 2300
    end
    local now = os.time()
    -- 連携になるよう 3秒あける。MB を邪魔しないよう 連携から 10秒あける。
    if player.vitals.tp >= 1000 and
	(acinspect.ws_time + 2) < now and (acinspect.sc_time + 10) < now then
	return true
    end
    if player.vitals.tp >= 2000 and
	(acinspect.ws_time + 1) < now and (acinspect.sc_time + 10) < now then
	-- TP:2000 超えは少しピーキーにする。
	return true
    end
--    if player.vitals.tp >= 2500 and (acinspect.sc_time + 10) < now then
	-- print("(now - sc_time):"..(now - acinspect.sc_time), acinspect.sc_time)
--	return true
--    end
    -- ドメインベーションはTP1000即撃ち
    if player.vitals.tp >= 1000 and utils.table.contains(acmob.domain_enemy_list, mob.name) then
	return true
    end
    if control.wstp ~= nil and control.wstp ~= -1 and control.wstp <= player.vitals.tp then
	return true
    end
    return false
end

--- WS をタスクに積む。
local function tick_request_ws()
    -- period の既定 10秒 では TP が余る。3秒に1回まで許す
    -- duration 3: WS の後、次の魔法まで 3 秒空ける。2 秒だと「魔法を唱える
    -- ことができない」になる (ログで確認)。以前の ws.exec の sleep 2 秒 +
    -- 次の tick で、実際に空いていたのも 3 秒前後だった
    local params = { level = actask.PRIORITY_HIGH, period = 3, duration = 3 }
    actask.set_task_ex("//ws exec", params)
end

--- WS を撃たないときのアビリティ/魔法。
local function tick_use_ability(player)
    if player.item_level > 99 then
        local commprob = get_send_command_prob_table(player.main_job, player.sub_job, 1)
--            io_chat.print(commprob)
	send_command_prob(commprob, control.period)
    end
end

--- 戦闘ターゲットがたまに外れる対策。とりあえずの方法。
local function tick_keep_attack()
    if iam_leader() or control.puller then
        if math.random() < 0.1 * control.period then  -- 平均 10 秒に 1 回
	    -- 詠唱中・WS の構え中や、同じ敵に送った直後は送らない
	    ac_target.send_attack('input /attack <t>',
				  windower.ffxi.get_mob_by_target("t"))
        end
    end
end

--- たまに左や右にずれる。前や後にも。
local function tick_jiggle()
    if control.calm or actask.busy() then
	return
    end
    send_command_prob({
	    { 10, 10, 'setkey a down; wait 0.1; setkey a up', 0 }, -- left
	    { 10, 10, 'setkey d down; wait 0.1; setkey d up', 0 }, -- right
	    { 20, 10, 'setkey w down; wait 0.1; setkey w up', 0 }, -- forward
	    { 20, 10, 'setkey s down; wait 0.1; setkey s up', 0 }, -- back
			}, control.period)
end

--- アンバス：マンドラ
local function tick_point_cheer()
    if not control.point_cheer then
	return
    end
    send_command_prob({
        { 200, 1, 'input /point <t>', 1 },
        { 100, 1, 'input /cheer <p1>', 1 },
        { 100, 1, 'input /cheer <p2>', 1 },
        { 100, 1, 'input /clap <p1>', 1 },
        { 100, 1, 'input /clap <p2>', 1 },
    }, control.period)
end

--- 戦闘中。リーダー、メンバー共通。
function M.tick(player, me, mob)
    -- print("battle/melee.tick")
    if not tick_keep_fighting(mob) then
	return  -- 走行は tick 末尾の ac_move.apply_run() が止める
    end
    tick_switch_to_prefer_mob(mob)
 ---   if not player or not player.target_index then
 ---       return
 ---   end
    --- サポ白はPLなので、ずっとインビジ
    if false and player.sub_job == "WHM" then
        if math.random(1, 100) <= 1 then
---            command.send('input /ma インビジ <me>')
---            runner.wait(2)
        end
        return
    end
    local enemy_pos = {}
    local me_pos = {}
    get_mob_position(enemy_pos, "t")
    get_mob_position(me_pos, "me")
    --- 戦闘してない？
    if enemy_pos.x == nil then
        print("if enemy_pos.x == nil")
        return
    end
    local dx = enemy_pos.x - me_pos.x
    local dy = enemy_pos.y - me_pos.y
    local dist =  math.sqrt(dx*dx + dy*dy)
    if actask.busy() then
	-- 詠唱・アビの最中 (task の duration 内) は動かない。動くと詠唱が
	-- 中断される。以前は prob の sleep で tick ごと止まっていたので
	-- 偶然守られていた
	ac_move.want_stop()
    elseif tick_approach_enemy(player, mob, dx, dy, dist) then
	return
    end
    --- atan2 のままだと右を向くので、90度の補正
--    local dir = math.atan2(dx, dy) - 3.14/2
--    windower.ffxi.turn(dir)
    turn_to_target("t")
    -- 詩人がクラリオンコールで枠を増やしている間は、歌を最優先にするため
    -- WS とアビ・魔法 (prob) を積まず、積んであった分も外す
    if player.main_job == "BRD" and job_BRD.clarion_growing() then
	actask.remove_task_ex("//ws exec")
	for _, p in ipairs(get_send_command_prob_table(player.main_job,
						       player.sub_job, 1)) do
	    actask.remove_task_ex(p[3])
	end
    elseif tick_want_ws(player, mob) then
	tick_request_ws()
	return
    else
	tick_use_ability(player)
    end
    tick_keep_attack()
    tick_jiggle()
    tick_point_cheer()
end

function M.incoming_text_handler(text)
    if string.contains(text, "遠くにいるため、コマンドが実行できない") then
	-- 今の <t> の事を言っている時だけ。別の敵なら <t> へ走っても届かない
	local t = windower.ffxi.get_mob_by_target("t")
	if t ~= nil and string.contains(text, t.name.."は遠くにいるため") then
	    if control.debug then
		io_chat.infof("遠いと言われたので %s に近づく dist:%.2f model_size:%.2f",
			      t.name, math.sqrt(t.distance), t.model_size or 0)
	    end
	    -- キーを直接押すと tick の移動とぶつかるので、tick の詰める
	    -- 処理 (tick_approach_enemy) に走らせる
	    approach_until = os.clock() + APPROACH_ON_FAR_SEC
	end
    end
end

return M
