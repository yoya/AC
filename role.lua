-- role(役割)関連の処理

local M = {}

local utils = require("utils")
local ac_party = require("ac/party")
local task = require("task")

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
