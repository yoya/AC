-- PT が複数の敵に絡まれた時、戦っていない敵を寝かせる。
--   2 匹     : 戦っていない 1 匹に、単体の スリプル / 魔物のララバイ
--   3 匹以上 : 戦っていない敵を中心に、範囲の スリプガ / 魔物達のララバイ
--              (範囲を使えなければ単体)
-- ジョブは決め打ちせず、メインかサポで唱えられれば使う。
-- 敵の記録 (絡んでいる・戦っている・寝ている・耐性) は role.lua が持つ

local M = {}

local ac_move = require 'ac/move'
local command = require 'command'
local control = require 'control'
local io_chat = require 'io/chat'
local io_net = require 'io/net'
local keyboard = require 'keyboard'
local pstatus = require 'player_status'
local res = require 'resources'
local role = require 'role'
local runner = require 'runner'
local task = require 'task'
local utils = require 'utils'

-- spell id と、撃つ距離の上限。上から順に、今唱えられるものを使う
local SINGLE = {
    { id = 471, dist = 15 },  -- 魔物のララバイII
    { id = 463, dist = 15 },  -- 魔物のララバイ
    { id = 259, dist = 20 },  -- スリプルII
    { id = 253, dist = 20 },  -- スリプル
}
local AREA = {
    { id = 377, dist = 15 },  -- 魔物達のララバイII
    { id = 376, dist = 15 },  -- 魔物達のララバイ
    { id = 274, dist = 20 },  -- スリプガII
    { id = 273, dist = 20 },  -- スリプガ
}

-- 最後に殴られてからこの秒数は、絡まれているとみなす (ac/move と同じ)
local ATTACKED_SEC = 10

-- <t> を合わせ直す回数と、1 回ごとの反映待ち
local TARGET_RETRY = 3
local TARGET_WAIT_SEC = 0.3
-- /ma <t> を送ってから、<t> が読まれるまでの待ち
local CAST_WAIT_SEC = 0.5

local SLEEP_COMMAND = '//sleep enemy'

local SCH_JOB_ID = 20
local ADDENDUM_BLACK = 402  -- 黒の補遺

-- 学者のスリプルは黒の補遺の間しか唱えられない。can_cast_spell は
-- 補遺を見ないので、学者のレベルだけで唱えられる時はここで確かめる
local function castable(id, player)
    if not ac_move.can_cast_spell(id) then
	return false
    end
    if utils.table.contains(player.buffs or {}, ADDENDUM_BLACK) then
	return true
    end
    local levels = res.spells[id].levels
    for _, j in ipairs({
	    { id = player.main_job_id, level = player.main_job_level },
	    { id = player.sub_job_id, level = player.sub_job_level } }) do
	local need = j.id ~= nil and j.id ~= SCH_JOB_ID and levels[j.id] or nil
	if need ~= nil and (j.level or 0) >= need then
	    return true
	end
    end
    return false
end

-- list の中で今唱えられる魔法と、届く範囲で一番近い敵。無ければ nil
local function pick(list, mobs, player)
    for _, s in ipairs(list) do
	if castable(s.id, player) then
	    local best = nil
	    for _, mob in ipairs(mobs) do
		if math.sqrt(mob.distance) <= s.dist and
		    (best == nil or mob.distance < best.distance) then
		    best = mob
		end
	    end
	    if best ~= nil then
		return res.spells[s.id], best
	    end
	end
    end
    return nil
end

-- 今撃つ魔法と相手。撃たないなら nil
function M.decide(player)
    if player == nil or not control.magic or
	(player.status ~= pstatus.IDLE and player.status ~= pstatus.ENGAGED) or
	(ac_move.auto and not ac_move.battle_paused) or  -- 走っている間は唱えられない
	role.sleep_casting() then  -- PT の誰かが唱えている。重ねない
	return nil
    end
    local enemies = role.party_enemies(ATTACKED_SEC)
    if #enemies < 2 then
	return nil
    end
    local targets = {}   -- 戦っていない、起きている、耐性の無い敵
    local fought = false
    for _, e in ipairs(enemies) do
	if role.is_fought(e.mob.id) then
	    fought = true
	elseif not e.asleep and not role.sleep_resistant(e.mob.name) then
	    table.insert(targets, e.mob)
	end
    end
    if #enemies >= 3 then
	local spell, mob = pick(AREA, targets, player)
	if spell ~= nil then
	    return spell, mob
	end
    end
    -- 単体は、どれと戦うかが決まってから。決まる前に寝かせると、
    -- これから殴る敵を寝かせてしまう
    if not fought then
	return nil
    end
    return pick(SINGLE, targets, player)
end

-- <t> を mob にする。できたら true。
-- ac/target の want は、掴めないと escape を押して戦闘中の <t> まで
-- 外すことがあるので使わない
local function set_target(mob)
    for _ = 1, TARGET_RETRY do
	local t = windower.ffxi.get_mob_by_target("t")
	if t ~= nil and t.id == mob.id then
	    return true
	end
	io_net.target_by_mob(mob)
	runner.wait(TARGET_WAIT_SEC)
    end
    local t = windower.ffxi.get_mob_by_target("t")
    return t ~= nil and t.id == mob.id
end

-- task が送る時に呼ばれる。積んだ後に状況が変わっているので、決め直す
local function sleep_sent()
    local spell, mob = M.decide(windower.ffxi.get_player())
    if spell == nil then
	return
    end
    if control.debug then
	io_chat.infof("寝かせる: %s → %s", spell.ja, mob.name)
    end
    -- /ma は敵の id を受け付けない (「コマンドでエラーがあった」になる)。
    -- 相手に <t> を合わせて撃ち、すぐ元の敵へ戻す
    local prev = windower.ffxi.get_mob_by_target("t")
    local locked = windower.ffxi.get_player().target_locked
    if locked then
	utils.target_lockon(false)  -- ロックしたままだと <t> が動かない
	runner.wait(0.1)
    end
    if set_target(mob) then
	command.send("input /ma "..spell.ja.." <t>")
	runner.wait(CAST_WAIT_SEC)
    else
	io_chat.warnf("寝かせる: %s を掴めないので見送る", mob.name)
    end
    if prev == nil then
	-- 寝かせた敵を <t> に残すと、加勢や攻撃魔法がそちらへ向く
	if windower.ffxi.get_mob_by_target("t") ~= nil then
	    keyboard.longpush_key("escape", 0.05)
	end
    elseif not set_target(prev) then
	io_chat.warnf("寝かせる: <t> を %s に戻せない", prev.name)
    elseif locked then
	utils.target_lockon(true)
    end
end

task.add_command_handler(SLEEP_COMMAND, sleep_sent)

function M.tick(player)
    -- command, delay, duration, period, eachfight
    local t = task.new_task(SLEEP_COMMAND, 0, 5, 5, false)
    if M.decide(player) ~= nil then
	task.set_task(task.PRIORITY_HIGH, t)
    else
	task.remove_task(task.PRIORITY_HIGH, t)
    end
end

return M
