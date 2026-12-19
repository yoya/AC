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

function M.tick(player)
end

return M
