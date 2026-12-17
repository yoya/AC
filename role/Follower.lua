-- フォロワー (リーダー以外) の待機時処理

local M = {}

local control = require 'control'
local runner = require 'runner'
local command = require 'command'
local utils = require 'utils'
local task = require 'task'
local acitem = require 'item'
local item_data = require 'item/data'
local acmob = require 'mob'
local ac_move = require 'ac/move'
local acprob = require 'prob'
local ac_party = require 'ac/party'
local pstatus = require 'player_status'
local ac_target = require 'ac/target'
local io_chat = require 'io/chat'

local crystal_ids = item_data.crystal_ids -- クリスタル/塊
local get_mob_position = acmob.get_mob_position
local turn_to_pos = ac_move.turn_to_pos
local turn_to_front = ac_move.turn_to_front

-- リーダーから離れているか。tick をまたいで保持する
local is_far = false

-- リーダーを見失った時に向かう、最後に見えた位置と、そこへ走る期限
local last_leader_pos = nil
local lost_leader_deadline = 0
-- 見えなくなってから、最後の位置へ走り続ける上限
local LOST_LEADER_SEC = 30

-- リーダーの交戦相手に乗る距離。これより遠い敵には乗らない
local JOIN_BATTLE_RANGE = 10

-- tick は control.period (既定 1秒) 周期。その間 run の向きを固定すると
-- 動くリーダーには追い付けないので、tick の中で向きを出し直しながら走る。
-- ac/move.lua の move_to が自動移動でやっているのと同じ考え方。
local FOLLOW_STEP_SEC = 0.15
local FOLLOW_STEP_NUM = 5

-- 走行速度 (yalm/秒)。最後のステップで走り過ぎないよう、残り距離を走る時間に
-- 直すのに使う。実際がこれより速くても FOLLOW_STEP_SEC で頭打ちになるだけなので、
-- 装備やマウントで速くなる分は見ずに基本値のままにしておく。
local RUN_SPEED = 5.0

-- 追従を始める距離と、止まる距離。tick 毎に引き直すと同じ場所で「遠い/近い」が
-- 入れ替わって落ち着かないので、追従が終わった時に一度だけ引いて、次に歩き出す
-- までその値を使う。開始と停止の間は必ず空ける (重なると振動する)。
local start_dist, start_dist_engaged, stop_dist

-- 直前の追従で走った向き。行き過ぎ (向きが反転) の検出に使う
local last_run_vec = nil

-- 歩き出す距離を乱数にしているのは、非戦闘時に人間らしい遅延を出すため
local roll_follow_dist = function()
    stop_dist = math.random(2, 3)
    start_dist = math.random(5, 6)
    start_dist_engaged = math.random(7, 8)
end
roll_follow_dist()

-- ワープギミックに寄る距離。これより遠い target は、ゾーンをまたいで
-- 別の mob を指した target_index とみなし、追わない
local WARP_GIMMICK_RANGE = 30

-- ワープギミックに着いたとみなす距離
local WARP_GIMMICK_STOP_DIST = 3

-- ワープギミックへ走っている最中か。走り出した後に条件が消える事が
-- あるので、止める為に覚えておく
local run_to_gimmick = false

-- p1 が乗り物系のワープギミックを触った時、追随する対象
local warp_gimmick_names = {
    "Home Point", "Survival Guide", "Waypoint",
    "Shimmering Circle", "Shaft Entrance",
    "Nunaarl Bthtrogg", "Undulating Confluence",
    "Echo Disseminator", "Veridical Conflux", -- WoE
    "Ethereal", "Affi", "Dremi", "Shiftrix", "Dimmian",
    "Diaphanous",  -- ソーティ
    "Swirling Vortex",  -- アポリオン
    "???",
}

local is_warp_gimmick = function(name)
    for _, n in ipairs(warp_gimmick_names) do
	if string.find(name, n) then
	    return true
	end
    end
    return false
end

-- 溜まったクリスタルをバッグに退避する
local stow_crystals = function()
    if not acitem.check_bags_freespace() then
        return
    end
    for _, id in pairs(crystal_ids) do
        if acitem.inventory_has_item(id) then
            acitem.move_to_bags(id)
        end
    end
end

-- マウント状態をリーダーに合わせる
local sync_mount = function(player, leader)
    if leader.status == pstatus.MOUNTED and player.status ~= pstatus.MOUNTED then
        command.send('input /mount ラプトル')
    elseif leader.status ~= pstatus.MOUNTED and player.status == pstatus.MOUNTED then
        command.send('input /dismount')
    end
end

-- リーダーが見えている間、最後の位置を覚えておく
local remember_leader = function(leader)
    last_leader_pos = {x = leader.x, y = leader.y}
    lost_leader_deadline = os.time() + LOST_LEADER_SEC
end

-- リーダーを追う。まだ追従中で戦闘に移れないなら true を返す。
-- engaged が真 (リーダーが戦闘中) のときは交戦を優先し、ゆるい追従は
-- 抑える。離れすぎたときだけ追いつく。
local follow_leader = function(me_pos, leader, engaged)
    local dx = leader.x - me_pos.x
    local dy = leader.y - me_pos.y
    local dz = leader.z - me_pos.z
    local dist = math.sqrt(dx*dx + dy*dy)
    local dist3 = math.sqrt(dx*dx + dy*dy + dz*dz*10)
    if dist3 > 50 then
	-- 離れ過ぎる時はフォローしない。追従中の状態は持ち越さない
	is_far = false
	last_run_vec = nil
	ac_move.want_stop()
	return false
    end
    local was_far = is_far
    if leader.hpp > 0 then
        if not engaged and dist > start_dist then
            is_far = true  -- 非戦闘時のゆるい追従
        elseif dist > start_dist_engaged then -- 離れすぎたらすぐ気付く (戦闘中でも)
            is_far = true
        end
    end
    if not is_far then
        ac_move.want_stop()
        last_run_vec = nil
        return false
    end
    if not was_far then
        -- 追従を始める時だけ。毎 tick 送ると視点が動きっぱなしになる
        turn_to_front()
    end
    local arrived = false
    for _ = 1, FOLLOW_STEP_NUM do
        local mob = ac_party.leader_mob()
        local me = windower.ffxi.get_mob_by_target("me")
        if mob == nil or mob.x == nil or me == nil then
            break  -- 見失った。次の tick で拾い直す
        end
        remember_leader(mob)
        dx = mob.x - me.x
        dy = mob.y - me.y
        dist = math.sqrt(dx*dx + dy*dy)
        if dist <= stop_dist then
            arrived = true
            break
        end
        if last_run_vec ~= nil and
            utils.vector.CosineSimilarity(last_run_vec, {x=dx, y=dy}) < 0 then
            -- 前に走った向きの逆を向いた = リーダーを追い越している。ここで
            -- 走ると追い越し直して往復になるので、着いたものとして止める
            arrived = true
            break
        end
        turn_to_pos(me.x, me.y, mob.x, mob.y)
        ac_move.want_run(dx, dy)
        last_run_vec = {x = dx, y = dy}
        -- 残り距離のぶんだけ走る。まるごと走ると stop_dist を踏み越える
        runner.wait(math.min(FOLLOW_STEP_SEC, (dist - stop_dist) / RUN_SPEED))
    end
    if not arrived then
        -- 最後のステップの後は距離を測っていない。古い距離で走り続けると
        -- 次の tick まで無補正で進んでリーダーを追い越すので、測り直して決める
        local mob = ac_party.leader_mob()
        local me = windower.ffxi.get_mob_by_target("me")
        if mob == nil or mob.x == nil or me == nil then
            ac_move.want_stop()  -- 測れないので走らせたままにしない
            return true
        end
        dx = mob.x - me.x
        dy = mob.y - me.y
        if math.sqrt(dx*dx + dy*dy) > stop_dist then
            return true  -- まだ遠いので今 tick は追従だけ
        end
    end
    is_far = false
    last_run_vec = nil
    ac_move.want_stop()
    roll_follow_dist()  -- 次に歩き出す距離を決める
    return false
end

-- リーダーが描画範囲外に出ると mob を引けない。そこで止まると永久に
-- 置いていかれるので、最後に見えた位置まで走って拾い直しを狙う。
local follow_lost_leader = function(me_pos)
    if last_leader_pos == nil or me_pos.x == nil then
        return
    end
    local dx = last_leader_pos.x - me_pos.x
    local dy = last_leader_pos.y - me_pos.y
    if math.sqrt(dx*dx + dy*dy) < 3 or os.time() > lost_leader_deadline then
        -- 着いた、もしくは追い切れない (ワープした等)。諦める
        last_leader_pos = nil
        is_far = false
        last_run_vec = nil
        ac_move.want_stop()
        return
    end
    turn_to_pos(me_pos.x, me_pos.y, last_leader_pos.x, last_leader_pos.y)
    ac_move.want_run(dx, dy)
    last_run_vec = {x = dx, y = dy}
end

-- 装備レベル的に戦闘に参加してよいか
local can_join_battle = function(player, leader)
    local item_level = player.item_level
    -- TODO: main_job_level リーダーが99以上で、自分が99未満なら戦闘しない
    -- item_level 100以下は戦闘しない
    if item_level < 100 then
        if control.debug then
            io_chat.printf("can_join_battle: item_level=%d < 100", item_level)
        end
        return false
    end
    -- 119未満は無理しない, 109 は頑張る。潜在外し
    if item_level < 109 then
        local mob = windower.ffxi.get_mob_by_target("bt")
        if mob == nil or mob.hpp > 90 then
            if control.debug then
                io_chat.printf("can_join_battle: item_level=%d bt=%s hpp=%s",
                    item_level, mob ~= nil and mob.name or "nil",
                    mob ~= nil and tostring(mob.hpp) or "nil")
            end
            return false  -- 戦闘直後は危ないので、戦いに参加しない
        end
    end
    return true
end

-- ギミックへ走っているなら止める
local stop_gimmick_run = function()
    if run_to_gimmick then
        run_to_gimmick = false
        ac_move.want_stop()
    end
end

-- p1 がワープギミックを触ったら、その target まで追随する。
-- run(true) のオートランだと、向いている方向へそのまま走り出す上に
-- 止める者がいないので、向きを合わせて座標で寄り、着いたら自分で止める
local follow_warp_gimmick = function(leader)
    if leader.target_index == 0 then
        stop_gimmick_run()
        return
    end
    local target = windower.ffxi.get_mob_by_index(leader.target_index)
    if target == nil or target.x == nil or not is_warp_gimmick(target.name) then
        stop_gimmick_run()
        return
    end
    local me = windower.ffxi.get_mob_by_target("me")
    if me == nil or me.x == nil then
        stop_gimmick_run()
        return
    end
    local dx = target.x - me.x
    local dy = target.y - me.y
    local dist = math.sqrt(dx*dx + dy*dy)
    if dist > WARP_GIMMICK_RANGE then
        stop_gimmick_run()
        return
    end
    ac_target.want(target)
    if dist <= WARP_GIMMICK_STOP_DIST then
        stop_gimmick_run()
        return
    end
    turn_to_pos(me.x, me.y, target.x, target.y)
    ac_move.want_run(dx, dy)
    run_to_gimmick = true
end

-- リーダーが戦っている敵を返す。まだ交戦していなければ nil
local leader_enemy = function(leader)
    -- リーダーが IPC で配ってくる index を優先する。他 PC の target_index は
    -- ロックオンしていないと届かず、古い値が残るので当てにならない。
    -- IPC ならリーダーが交戦した時点で分かるので、claim を待つより数秒早い
    local index, id = ac_party.get_leader_enemy()
    if index ~= nil then
        local mob = windower.ffxi.get_mob_by_index(index)
        if mob == nil or (id ~= nil and id ~= 0 and mob.id ~= id) then
            if control.debug then
                io_chat.printf("leader_enemy: index=%s id=%s mob=%s mob.id=%s (取得不可/id不一致)",
                    tostring(index), tostring(id),
                    mob ~= nil and mob.name or "nil",
                    mob ~= nil and tostring(mob.id) or "nil")
            end
            return nil  -- ゾーンをまたいで index が別の mob を指している
        end
        if not acmob.is_enemy(mob) then
            if control.debug then
                io_chat.printf("leader_enemy: %s is_enemy=false status=%s spawn_type=%s valid_target=%s target_type=%s",
                    mob.name, tostring(mob.status), tostring(mob.spawn_type),
                    tostring(mob.valid_target), tostring(mob.target_type))
            end
            return nil
        end
        return mob
    end
    -- IPC が来ていない (リーダーが古い AC、もしくは落ちている) 時の従来経路
    if leader.status ~= pstatus.ENGAGED or leader.target_index == 0 then
        return nil
    end
    local mob = windower.ffxi.get_mob_by_index(leader.target_index)
    if mob == nil or mob.status ~= pstatus.ENGAGED then
        return nil  -- 敵と戦闘開始してなければ様子見
    end
    -- 交戦相手が敵であることを確かめる。leader.target_index は他 PC の
    -- 情報なので更新が遅れ、戦闘前に触っていた味方や NPC を指したままの
    -- ことがある。status 1 (戦闘中) は PC もフェイスも取る値なので、上の
    -- 検査では抜けてしまう
    if not acmob.is_enemy(mob) then
        return nil
    end
    return mob
end

-- 交戦する敵を決める。リーダーが戦っている敵が最優先。リーダーがまだ
-- 交戦していない間だけ、自分に絡んでいる敵 (bt) や味方にヘイトが向いて
-- いる敵を拾う。順序を逆にすると、リーダーが次の敵に移った時に各自が
-- バラバラの敵を掴んで落ち着かない。
local search_enemy = function(leader, me_pos)
    -- 遠くの敵には乗らない。乗ると follow_leader を飛ばして敵へ直進するので、
    -- 釣ってキャンプへ戻るリーダーとすれ違い、道中の敵にリンクする。
    -- 追従でリーダーに追い付けば、その敵は自然と範囲に入る
    local mob = leader_enemy(leader)
    if mob ~= nil then
        local dx = mob.x - me_pos.x
        local dy = mob.y - me_pos.y
        local dist = math.sqrt(dx*dx + dy*dy)
        if dist <= JOIN_BATTLE_RANGE then
            return mob
        end
        if control.debug then
            io_chat.printf("search_enemy: %s dist=%.1f > JOIN_BATTLE_RANGE(%d)",
                mob.name, dist, JOIN_BATTLE_RANGE)
        end
    end
    -- bt は倒した敵が消えるまで残る。素通しすると死体を交戦相手として
    -- 掴み続け、その間 tick_idle が追従を飛ばして死体の上で止まる。
    -- 他の2つと同じ検査を通す。
    mob = windower.ffxi.get_mob_by_target("bt")
    if mob ~= nil and acmob.is_mob_attackable(mob) then
        return mob
    end
    return acmob.search_nearest_mob(me_pos, {
        range = control.enemy_range,
        linked_only = true,
    })
end

-- 上の探し方で見つからないのに、すぐ近くでリーダーが戦っている時の最後の手。
-- クライアントの <bt> に任せてタゲを合わせ、掴めた <t> を交戦相手にする
local target_bt = function(leader, me_pos, why)
    if leader.status ~= pstatus.ENGAGED then
        return nil
    end
    local dx = leader.x - me_pos.x
    local dy = leader.y - me_pos.y
    if math.sqrt(dx*dx + dy*dy) > JOIN_BATTLE_RANGE then
        return nil
    end
    local index = ac_party.get_leader_enemy()
    local le = index ~= nil and windower.ffxi.get_mob_by_index(index) or nil
    local bt = windower.ffxi.get_mob_by_target("bt")
    -- 倒した直後はリーダーがまだ交戦中のまま、配られる敵は無く <bt> は死体
    -- になる。この時に合わせ直しても必ず空振りしていた (計装で 5/5)。
    -- 掴めない時の合わせ直しは <bt> が死体でも次の敵を掴めていたので除く
    if why == "探索失敗" and (le == nil or not acmob.is_mob_attackable(le)) and
        (bt == nil or not acmob.is_mob_attackable(bt)) then
        return nil
    end
    command.send('input /target <bt>')
    runner.wait(0.3)  -- <t> に反映されるまで待つ
    local mob = windower.ffxi.get_mob_by_target("t")
    if mob == nil or not acmob.is_mob_attackable(mob) then
        return nil
    end
    return mob
end

-- 決めた敵に交戦する。間合いを詰めるのは交戦した後
local attack_enemy = function(mob, item_level)
    ac_move.want_stop()
    if not ac_target.want(mob) then
        if control.debug then
            io_chat.printf("attack_enemy: %s ターゲットを掴めない", mob.name)
        end
        return "want失敗"  -- 掴めていない。撃つと味方を殴りに行く
    end
    if item_level < 119 and mob.hpp >= 100 then
        if control.debug then
            io_chat.printf("attack_enemy: %s hpp=%d item_level=%d のため待機",
                mob.name, mob.hpp, item_level)
        end
        return "IL待機"  -- 装備が薄いので、リーダーが削るまで待つ
    end
    -- /attack は距離に関係なく通る。近接の間合いまで詰めてから撃っていた頃は、
    -- 到着するまでの 1〜2 tick 参戦できなかった。掴めた時点で撃つ
    ac_target.send_attack('input /attack <t>', mob)
    task.reset_by_fight()
    -- 撃った後もこの tick のうちに寄っておく。次の tick からは status が
    -- ENGAGED になり、間合いは battle/melee.tick_approach_enemy が詰める
    local me = windower.ffxi.get_mob_by_target("me")
    if me == nil or me.x == nil then
        return "attack送信"
    end
    local dx = mob.x - me.x
    local dy = mob.y - me.y
    if math.sqrt(dx*dx + dy*dy) > 5 then
        turn_to_pos(me.x, me.y, mob.x, mob.y)
        ac_move.want_run(dx, dy)
    end
    return "attack送信"
end

-- 敵が決まっているのに非戦闘のまま続く tick 数。同じ敵の間だけ数える
local stuck_mob_id = nil
local stuck_count = 0
-- これだけ続いたら <bt> でタゲを合わせ直す
local STUCK_RETRY_BT = 2

local count_stuck = function(mob)
    if mob.id ~= stuck_mob_id then
        stuck_mob_id = mob.id
        stuck_count = 0
    end
    stuck_count = stuck_count + 1
    return stuck_count
end

-- ゾーン移動やワープをまたぐと、覚えている座標は別の場所を指す。そこへ
-- 走り続けないよう、走るのを止めて覚えた位置を捨てる
function M.reset_move()
    is_far = false
    last_leader_pos = nil
    lost_leader_deadline = 0
    last_run_vec = nil
    run_to_gimmick = false
    -- ゾーンチェンジ中やログアウト後は me を引けない。その時は走っていない
    if windower.ffxi.get_mob_by_target("me") ~= nil then
        ac_move.want_stop()
    end
end

-- control.attack が変わった時だけ報せる為。毎 tick 出すと埋もれる
local last_attack = nil

-- 参戦する敵を見つけてからタスクを止め始めた時刻 (os.clock)。Leader と同じ
local defer_since = nil
local DEFER_MAX_SEC = 10
local last_idle_at = nil  -- 前に呼ばれた時刻。戦闘中は呼ばれない

function M.tick_idle(player, me)
    if not player then
        return
    end
    -- しばらく呼ばれていなければ (戦闘していた)、次の敵では止め直す
    local now = os.clock()
    if last_idle_at ~= nil and now - last_idle_at > 3 then
        defer_since = nil
    end
    last_idle_at = now
    stow_crystals()
    local me_pos = {}
    get_mob_position(me_pos, "me")
    -- フォローする対象は party スロット p1 ではなく実リーダー
    local leader = ac_party.leader_mob()
    if leader == nil or leader.x == nil then
        stop_gimmick_run()
        follow_lost_leader(me_pos)  -- リーダーがいない / 描画範囲外
        return
    end
    remember_leader(leader)
    sync_mount(player, leader)
    local joinable = can_join_battle(player, leader)
    if control.debug and control.attack ~= last_attack then
        io_chat.printf("tick_idle: control.attack=%s", tostring(control.attack))
        last_attack = control.attack
    end
    local enemy = nil
    if joinable and control.attack then
        enemy = search_enemy(leader, me_pos) or target_bt(leader, me_pos, "探索失敗")
    end
    if enemy ~= nil then
        -- 参戦する敵が決まったら、強化やアビより先に殴りかかる。Leader と同じ。
        -- 掴めない敵で強化が止まり続けないよう、続けて止めるのは
        -- DEFER_MAX_SEC まで
        if defer_since == nil then
            defer_since = now
        end
        if now - defer_since < DEFER_MAX_SEC then
            task.defer(2)
        end
        -- 交戦相手が決まったら移動は敵基準にする。リーダーと敵の両方を
        -- 追うと、行き先が tick 毎に入れ替わって落ち着かない。
        is_far = false
        last_run_vec = nil
    elseif follow_leader(me_pos, leader, leader.status == pstatus.ENGAGED) then
        defer_since = nil
        return  -- まだリーダーに追従中
    end
    if not joinable then
        stop_gimmick_run()
        return
    end
    -- ワープギミックは attack が off でも追随する
    follow_warp_gimmick(leader)
    if enemy ~= nil then
        local reason = attack_enemy(enemy, player.item_level)
        -- 見つけた敵に撃っても交戦にならない (掴めない等) 時は、クライアントの
        -- <bt> でタゲを合わせ直して撃つ。IL待機はわざと待っているので除く
        -- /attack を送って交戦の成立を待っている間 (3 秒) は合わせ直さない。
        -- 以前は待ち中の 2 tick 目から毎 tick 合わせ直し (計装で 1 体あたり
        -- 約 2.7 回、0.3 秒ずつ)、その後の /attack も再送の間隔で送られなかった
        if count_stuck(enemy) >= STUCK_RETRY_BT and reason ~= "IL待機" and
            not ac_target.attack_pending(enemy) then
            local bt = target_bt(leader, me_pos, "掴めない")
            if bt ~= nil then
                ac_target.send_attack('input /attack <t>', bt)
                task.reset_by_fight()
            end
        end
        acprob.clear_prob_recast_time()
    else
        defer_since = nil
        ac_target.clear()
    end
end

return M
