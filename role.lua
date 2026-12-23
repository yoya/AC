-- role(役割)関連の処理

local M = {}

local utils = require("utils")
local ac_party = require("ac/party")
local task = require("task")
local acmob = require("mob")
local pstatus = require("player_status")

local tank_jobs = { "PLD", "RUN", "WAR", "SAM", "DNC" }
local skill_chain_jobs = { "WAR", "MNK", "DRK", "SAM", "DRG", "THF", "RNG", "NIN", "DNC", "COR" }
local magic_burst_jobs = { "BLM", "SCH", "GEO" }
local range_jobs = { "RNG", "COR" }
local healer_jobs = { "WHM", "RDM", "SCH", "PLD" }
    
-- job (メインジョブの英略称) がタンクジョブか
function M.is_tank_job(job)
    return utils.table.contains(tank_jobs, job)
end

function M.iam_tank_job()
    local player = windower.ffxi.get_player()
    return M.is_tank_job(player.main_job)
end
function M.iam_skill_chain_job()
    local player = windower.ffxi.get_player()
    return utils.table.contains(skill_chain_jobs, player.main_job)
end
function M.iam_magic_burst_job()
    local player = windower.ffxi.get_player()
    return utils.table.contains(magic_burst_jobs, player.main_job) 
end
function M.iam_healer_job()
    local player = windower.ffxi.get_player()
    return utils.table.contains(healer_jobs, player.main_job) or
	utils.table.contains(healer_jobs, player.sub_job)
end

--
-- パーティのタンク役
--
-- 1. タンク役のジョブ (TANK_ROLE_JOBS) のメンバーがいれば、その人
-- 2. いなければ、敵のターゲットを引き受けている時間が一番長いメンバー
-- 複数いる時は、引き受けている時間が長い方。

M.TANK_ROLE_JOBS = { "RUN", "PLD", "NIN" }

-- 引き受けた時間は、役割が変わった時に古い記録を引きずらないよう
-- この秒数で半分に減らす
local HOLD_HALF_LIFE_SEC = 300
-- 同じ敵が同じ相手を続けて攻撃した間隔のうち、足すのはこれまで
-- (戦闘の切れ目などで間が空いた分は数えない)
local HOLD_GAP_MAX_SEC = 10
-- 敵ごとの最後の攻撃を覚えておく秒数
local ENEMY_FORGET_SEC = 60

local hold = {}        -- メンバーの id => { score=引き受けた秒, at=os.clock }
local enemy_last = {}  -- 敵の id => { target=id, at=os.clock }

local function decayed(e, now)
    return e.score * 0.5 ^ ((now - e.at) / HOLD_HALF_LIFE_SEC)
end

-- 敵 (enemy_id) が自分かパーティメンバー (target_id) に通常攻撃 / TP 技を
-- した (incoming/chunk の 0x028 から呼ぶ)
function M.on_enemy_action(enemy_id, target_id)
    M.on_enemy_awake(enemy_id)
    local now = os.clock()
    local last = enemy_last[enemy_id]
    if last ~= nil and last.target == target_id then
	local e = hold[target_id] or { score = 0, at = now }
	e.score = decayed(e, now) + math.min(now - last.at, HOLD_GAP_MAX_SEC)
	e.at = now
	hold[target_id] = e
    end
    enemy_last[enemy_id] = { target = target_id, at = now }
    for id, l in pairs(enemy_last) do
	if now - l.at > ENEMY_FORGET_SEC then
	    enemy_last[id] = nil
	end
    end
end

-- id が、どれかの敵に sec 秒以内に攻撃された (今タゲを取っている)
function M.targeted(id, sec)
    local now = os.clock()
    for _, l in pairs(enemy_last) do
	if l.target == id and now - l.at <= sec then
	    return true
	end
    end
    return false
end

-- 敵の睡眠と、PT が戦っている敵の記録 (incoming/chunk の 0x028 / 0x029 から)

local SLEEP_STATUS = { [2] = true, [19] = true }
-- 敵を寝かせる魔法・歌
local SLEEP_SPELLS = {
    [253] = true, [259] = true, [273] = true, [274] = true,  -- スリプル・スリプガ
    [376] = true, [377] = true, [463] = true, [471] = true,  -- ララバイ
}
-- res/action_messages.lua
local MSG_LANDED = { [236] = true, [237] = true, [268] = true, [270] = true,
		     [271] = true, [272] = true, [277] = true, [278] = true,
		     [279] = true }
local MSG_IMMUNE = { [655] = true, [656] = true }  -- 完全にレジスト
local MSG_RESIST = { [75] = true, [85] = true, [283] = true, [284] = true }

-- 寝ない敵。名前に含まれていれば寝かせない
local SLEEP_RESISTANT_NAMES = {
    "Demisang",  -- ソーティのフォモル
}
-- 続けてこの回数レジストされた敵は、しばらく寝かせない。同じ名前の敵が何匹も
-- いる所で全部を諦めないよう、名前でなく 1 匹ずつ数える
local SLEEP_RESIST_MAX = 3
local SLEEP_RESIST_SEC = 60  -- 最後のレジストからこの秒が過ぎたら、また試す
local FOUGHT_SEC = 8       -- PT が最後に殴ってから、戦っているとみなす秒
local SLEEP_CAST_SEC = 5   -- 詠唱開始から着弾までの上限

local slept = {}          -- 敵の id => 睡眠が切れる時刻 (os.clock)
local fought_at = {}      -- 敵の id => PT が最後に殴った時刻
local resisted = {}       -- 敵の id => { count=続けてレジストされた回数, at=時刻 }
local immune_names = {}   -- 完全にレジストした敵の名前
local sleepable_names = {}  -- 一度でも寝た敵の名前
local sleep_cast_at = nil -- PT の誰かが寝かせる魔法を唱え始めた時刻

-- PT が敵を殴った (通常攻撃・遠隔・WS)
function M.on_party_attack(enemy_id)
    local now = os.clock()
    fought_at[enemy_id] = now
    for id, at in pairs(fought_at) do
	if now - at > FOUGHT_SEC then
	    fought_at[id] = nil
	end
    end
end

-- PT が今戦っている敵か。殴り始める前でも、自分が交戦中の <t> と、
-- リーダーが IPC で配った交戦相手は含める
function M.is_fought(enemy_id)
    local at = fought_at[enemy_id]
    if at ~= nil and os.clock() - at <= FOUGHT_SEC then
	return true
    end
    local player = windower.ffxi.get_player()
    local t = windower.ffxi.get_mob_by_target("t")
    if player ~= nil and player.status == pstatus.ENGAGED and
	t ~= nil and t.id == enemy_id then
	return true
    end
    local _, leader_enemy_id = ac_party.get_leader_enemy()
    return leader_enemy_id == enemy_id
end

-- PT の誰かが魔法を唱え始めた
function M.on_party_cast_start(spell_id)
    if SLEEP_SPELLS[spell_id] then
	sleep_cast_at = os.clock()
    end
end

function M.sleep_casting()
    return sleep_cast_at ~= nil and os.clock() - sleep_cast_at < SLEEP_CAST_SEC
end

-- PT の誰かの寝かせる魔法が enemy_id に着弾した。duration は効果時間
function M.on_party_sleep(spell_id, enemy_id, message, status, duration)
    if not SLEEP_SPELLS[spell_id] then
	return
    end
    sleep_cast_at = nil
    local now = os.clock()
    local mob = windower.ffxi.get_mob_by_id(enemy_id)
    local name = mob ~= nil and mob.name or nil
    if MSG_LANDED[message] and SLEEP_STATUS[status] then
	slept[enemy_id] = now + duration
	resisted[enemy_id] = nil
	if name ~= nil then
	    sleepable_names[name] = true
	    immune_names[name] = nil
	end
    elseif name ~= nil and MSG_IMMUNE[message] and not sleepable_names[name] then
	immune_names[name] = true
    elseif (MSG_IMMUNE[message] or MSG_RESIST[message]) and
	(slept[enemy_id] or 0) <= now then  -- もう寝ている敵に効かないのは耐性でない
	local r = resisted[enemy_id]
	local count = r ~= nil and now - r.at <= SLEEP_RESIST_SEC and r.count or 0
	resisted[enemy_id] = { count = count + 1, at = now }
    end
    if require('control').debug then
	require('io/chat').printf("寝かせた結果: %s (%s) message:%s 続けてレジスト:%d",
	    tostring(name), tostring(enemy_id), tostring(message),
	    resisted[enemy_id] ~= nil and resisted[enemy_id].count or 0)
    end
end

-- 敵が攻撃してきた。寝ていない
function M.on_enemy_awake(enemy_id)
    slept[enemy_id] = nil
end

-- 敵の状態異常が切れた
function M.on_status_off(enemy_id, status)
    if SLEEP_STATUS[status] and slept[enemy_id] ~= nil then
	slept[enemy_id] = math.min(slept[enemy_id], os.clock())
    end
end

-- 寝かせようとしない敵か
function M.sleep_resistant(mob)
    for _, n in ipairs(SLEEP_RESISTANT_NAMES) do
	if string.find(mob.name, n, 1, true) then
	    return true
	end
    end
    if immune_names[mob.name] then
	return true
    end
    local r = resisted[mob.id]
    return r ~= nil and r.count >= SLEEP_RESIST_MAX and
	os.clock() - r.at <= SLEEP_RESIST_SEC
end

-- 追ってきているだけで、まだ殴ってこない敵。走っていると追いつかれず、攻撃の
-- パケットも claim も付かないので、敵の様子から見分ける: 戦闘状態で、誰にも
-- claim されていないか PT の claim で、近くの PT メンバーの方を向き続けている
local CHASE_RANGE = 20      -- 向いている相手までの距離
local CHASE_ANGLE = 0.35    -- 向きのずれ (ラジアン。約 20 度)
local CHASE_HOLD_SEC = 1    -- 続けてこれだけ向いていたら、追われているとみなす
local CHASE_SCAN_SEC = 0.5  -- 全 mob を見るので、この間隔でしか調べない
local chase_since = {}      -- 敵の id => 向き始めた時刻
local chase_scan_at = nil

local function faces_member(mob, members)
    -- 敵の向き facing から前方の角度を出す (job/THF の enemy_facing_me と同じ)
    local front = math.atan2(-math.sin(mob.facing), math.cos(mob.facing))
    for _, m in ipairs(members) do
	local dx, dy = m.x - mob.x, m.y - mob.y
	if dx * dx + dy * dy <= CHASE_RANGE * CHASE_RANGE then
	    local diff = math.abs(math.atan2(dy, dx) - front)
	    if math.min(diff, 2 * math.pi - diff) <= CHASE_ANGLE then
		return true
	    end
	end
    end
    return false
end

-- 計装 (ac debug on の時だけ)。追われているのに止まらない時に、どの条件で
-- 外れたかを見る。10 以内で一番近い敵の状態を、3 秒ごとに出す
local chase_noted_at = 0
local function note_nearest(me)
    if not require('control').debug or me == nil or
	os.clock() - chase_noted_at < 3 then
	return
    end
    local best = nil
    for _, mob in pairs(windower.ffxi.get_mob_array()) do
	if mob.x ~= nil and mob.distance <= 100 and acmob.is_enemy(mob) and
	    (best == nil or mob.distance < best.distance) then
	    best = mob
	end
    end
    if best ~= nil then
	chase_noted_at = os.clock()
	require('io/chat').printf(
	    "追跡判定: %s 距離:%.1f status:%s claim:%s 向き:%.2f 自分の方角:%.2f 追跡中:%s",
	    best.name, math.sqrt(best.distance), tostring(best.status),
	    tostring(best.claim_id), best.facing or 99,
	    math.atan2(me.y - best.y, me.x - best.x),
	    tostring(chase_since[best.id] ~= nil))
    end
end

local function scan_chasers(members)
    local now = os.clock()
    if chase_scan_at ~= nil and now - chase_scan_at < CHASE_SCAN_SEC then
	return
    end
    chase_scan_at = now
    local since = {}
    for _, mob in pairs(windower.ffxi.get_mob_array()) do
	if mob.status == pstatus.ENGAGED and mob.x ~= nil and mob.facing ~= nil and
	    acmob.is_enemy(mob) and
	    (mob.claim_id == 0 or acmob.is_mob_linked(mob)) and
	    faces_member(mob, members) then
	    since[mob.id] = chase_since[mob.id] or now
	end
    end
    chase_since = since
    note_nearest(members[1])
end

-- PT に絡んでいて、まだ戦っている敵。{ { mob=, asleep= }, ... }
-- 自分か PT メンバーを sec 秒以内に攻撃した敵と、追ってきている敵と、PT が
-- 寝かせた敵。寝ている間は殴ってこないので、起きてから sec 秒までは絡んで
-- いるとみなす
function M.party_enemies(sec)
    local party = windower.ffxi.get_party()
    local ids = {}
    local members = {}
    for i = 0, 5 do
	local member = party and party["p"..i]
	if member ~= nil and member.mob ~= nil then
	    ids[member.mob.id] = true
	    if member.mob.x ~= nil then
		table.insert(members, member.mob)
	    end
	end
    end
    local now = os.clock()
    local found = {}
    scan_chasers(members)
    for enemy_id, at in pairs(chase_since) do
	if now - at >= CHASE_HOLD_SEC then
	    found[enemy_id] = true
	end
    end
    for enemy_id, l in pairs(enemy_last) do
	if ids[l.target] and now - l.at <= sec then
	    found[enemy_id] = true
	end
    end
    for enemy_id, until_at in pairs(slept) do
	if now - until_at <= sec then
	    found[enemy_id] = true
	else
	    slept[enemy_id] = nil
	end
    end
    local enemies = {}
    for enemy_id in pairs(found) do
	local mob = windower.ffxi.get_mob_by_id(enemy_id)
	-- 倒した敵や、諦めて戻った敵は数えない
	if mob ~= nil and mob.status == pstatus.ENGAGED and
	    acmob.is_mob_attackable(mob) then
	    table.insert(enemies, { mob = mob, asleep = (slept[enemy_id] or 0) > now })
	end
    end
    return enemies
end

-- party_enemies のうち、次に戦う 1 匹。起きている敵を先に、その中では
-- 今 <t> に掴んでいる敵、自分に近い敵の順。いなければ nil
function M.party_attacker(sec)
    local t = windower.ffxi.get_mob_by_target("t")
    local best, best_rank = nil, nil
    for _, e in ipairs(M.party_enemies(sec)) do
	local rank = (e.asleep and 2 or 0) +
	    ((t ~= nil and t.id == e.mob.id) and 0 or 1)
	if best == nil or rank < best_rank or
	    (rank == best_rank and e.mob.distance < best.distance) then
	    best, best_rank = e.mob, rank
	end
    end
    return best
end

-- id のメンバーが敵のターゲットを引き受けた秒 (減らした後)
function M.hold_score(id)
    local e = hold[id]
    return e ~= nil and decayed(e, os.clock()) or 0
end

function M.is_tank_role_job(job)
    return utils.table.contains(M.TANK_ROLE_JOBS, job)
end

-- パーティのタンク役。{ mob=, job=, score=, by="job"|"hold" } か、決められ
-- なければ nil。同じゾーンにいて戦闘不能でないメンバー (自分を含む) から選ぶ
function M.party_tank()
    local party = windower.ffxi.get_party()
    if party == nil then
	return nil
    end
    local best = nil
    for i = 0, 5 do
	local member = party["p"..i]
	local m = member and member.mob
	if m ~= nil and member.hpp > 0 then
	    local info = member.id ~= nil and ac_party.member_table[member.id] or nil
	    local job = info ~= nil and info.main_job or nil
	    if i == 0 then
		local player = windower.ffxi.get_player()
		job = player and player.main_job
	    end
	    local by_job = job ~= nil and M.is_tank_role_job(job)
	    local score = M.hold_score(m.id)
	    if (by_job or score > 0) and (best == nil or
		(by_job and best.by ~= "job") or
		((by_job == (best.by == "job")) and score > best.score)) then
		best = { mob = m, job = job, score = score,
			 by = by_job and "job" or "hold" }
	    end
	end
    end
    return best
end

-- ブリンクを唱えてよいか (prob の行の when)。パーティの盾役 (party_tank) でなく、
-- 他にする事が無い時だけ。かかっているかは prob が player.buffs で見る
function M.blink_when(player)
    local tank = M.party_tank()
    if tank ~= nil and tank.mob.id == player.id then
	return false
    end
    return task.idle()
end

-- prob の行の when (prob.lua の send_command_need) に使う条件。
-- when(player, member): member は <pN> の時の get_party() の行、<me> と <t> では nil

-- MP に余裕がある (急がない魔法に使う)
function M.when_mp(player)
    return (player.vitals.mpp or 0) >= 50
end

-- MP が減っている (アスピル等)
function M.when_low_mp(player)
    return (player.vitals.mpp or 100) < 50
end

-- 自分の HP が減っている
function M.when_self_hurt(player)
    return (player.vitals.hpp or 100) < 75
end

-- 対象のメンバーが戦闘不能
function M.when_dead(_, member)
    return member ~= nil and member.hpp == 0
end

-- 対象のメンバーの HP がかなり減っている (ケアルV/VI 等)
function M.when_badly_hurt(_, member)
    return member ~= nil and member.hpp > 0 and member.hpp < 40
end

-- パーティの 3 人以上の HP が 70% 未満 (ケアルガ等)
function M.when_party_hurt()
    local party = windower.ffxi.get_party()
    local n = 0
    for i = 0, 5 do
	local m = party and party["p"..i]
	if m ~= nil and m.hpp > 0 and m.hpp < 70 then
	    n = n + 1
	end
    end
    return n >= 3
end

-- ペットがいる
function M.when_pet()
    return windower.ffxi.get_mob_by_target("pet") ~= nil
end

function M.when_no_pet()
    return windower.ffxi.get_mob_by_target("pet") == nil
end

-- 対象 (member が nil なら自分) に、ids のどれかがかかっているか
local function has_any(player, member, ids)
    local buffs
    if member == nil then
	buffs = player.buffs
    else
	local info = member.id ~= nil and ac_party.member_table[member.id] or nil
	buffs = info ~= nil and info.buffs or nil
    end
    for _, id in ipairs(buffs or {}) do
	if utils.table.contains(ids, id) then
	    return true
	end
    end
    return false
end

local WEIGHT_STATUS = { 12, 567 }

-- 同じゾーンで生きている、ヘヴィのメンバー (自分を含む。フェイスは除く)。
-- { { slot="p0"〜"p5", name=, mob= (見えなければ nil) }, ... }
function M.weighted_members()
    local party = windower.ffxi.get_party()
    local player = windower.ffxi.get_player()
    local found = {}
    if party == nil or party.p0 == nil or player == nil then
	return found
    end
    for i = 0, 5 do
	local slot = "p"..i
	local m = party[slot]
	if m ~= nil and m.zone == party.p0.zone and (m.hpp or 0) > 0 and
	    not (m.mob ~= nil and m.mob.is_npc) and
	    has_any(player, i > 0 and m or nil, WEIGHT_STATUS) then
	    table.insert(found, { slot = slot, name = m.name, mob = m.mob })
	end
    end
    return found
end

-- 状態異常を治す魔法と、治す status id
local STATUS_CURES = {
    { "ストナ", { 7 } },               -- 石化
    { "カーズナ", { 9, 15, 20 } },     -- 呪い・死の宣告
    { "パラナ", { 4 } },               -- 麻痺
    { "サイレナ", { 6 } },             -- 静寂
    { "ウィルナ", { 8, 31 } },         -- 病気
    { "ブライナ", { 5 } },             -- 暗闇
    { "ポイゾナ", { 3 } },             -- 毒
    -- イレースで消せる弱体 (重さ・スロウ・アドル・属性DoT・ディア/バイオ・
    -- 能力値ダウン・各種ダウン・レクイエム・エレジー)
    { "イレース", { 12, 13, 21, 128, 129, 130, 131, 132, 133, 134, 135,
		    136, 137, 138, 139, 140, 141, 142, 144, 145, 146, 147,
		    148, 149, 167, 174, 175, 192, 194 } },
}

-- 自分と p1〜p5 に、状態異常を治す行を作る。prob の表に足して使う
function M.status_cure_rows(prob)
    local rows = {}
    for _, cure in ipairs(STATUS_CURES) do
	local name, ids = cure[1], cure[2]
	for _, t in ipairs({ "me", "p1", "p2", "p3", "p4", "p5" }) do
	    table.insert(rows, { prob, 5, "input /ma "..name.." <"..t..">", 3,
				 when = function(player, member)
				     return has_any(player, member, ids)
				 end })
	end
    end
    return rows
end

-- p1〜p5 の戦闘不能に、name の魔法をかける行を作る (アレイズ・レイズIII)
function M.raise_rows(prob, name)
    local rows = {}
    for i = 1, 5 do
	table.insert(rows, { prob, 30, "input /ma "..name.." <p"..i..">", 8,
			     when = M.when_dead })
    end
    return rows
end

-- p1〜p5 の HP がかなり減った時に、name の魔法をかける行を作る (ケアルV/VI)
function M.heal_rows(prob, name)
    local rows = {}
    for i = 1, 5 do
	table.insert(rows, { prob, 5, "input /ma "..name.." <p"..i..">", 3,
			     when = M.when_badly_hurt })
    end
    return rows
end

-- rows を tbl の末尾に足す
function M.append_rows(tbl, rows)
    for _, r in ipairs(rows) do
	table.insert(tbl, r)
    end
    return tbl
end

function M.tick(player)
end

return M
