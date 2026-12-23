-- 戦闘が終わった後、ヘヴィのメンバーを治す。足が遅いまま移動を始めると、
-- リーダーに置いていかれる。ac move のリーダーは治るまで待つ (ac/move)
-- イレースかヒーリングワルツを、メインかサポで使えるキャラが使う

local M = {}

local ac_move = require 'ac/move'
local command = require 'command'
local control = require 'control'
local io_chat = require 'io/chat'
local pstatus = require 'player_status'
local role = require 'role'
local task = require 'task'
local utils = require 'utils'

local ERASE = 143             -- イレース
local ERASE_WHM_LEVEL = 32
local WHM_JOB_ID = 3
local ADDENDUM_WHITE = 401    -- 白の補遺
local HEALING_WALTZ = 194     -- ヒーリングワルツ
local HEALING_WALTZ_RECAST_ID = 215
local HEALING_WALTZ_TP = 200
local CURE_RANGE = 20

local CURE_COMMAND = '//cure weight'

-- 学者のイレースは白の補遺の間しか唱えられない。can_cast_spell は補遺を見ない
local function can_erase(player)
    if not control.magic or not ac_move.can_cast_spell(ERASE) then
	return false
    end
    return utils.table.contains(player.buffs or {}, ADDENDUM_WHITE) or
	(player.main_job_id == WHM_JOB_ID and player.main_job_level >= ERASE_WHM_LEVEL) or
	(player.sub_job_id == WHM_JOB_ID and (player.sub_job_level or 0) >= ERASE_WHM_LEVEL)
end

local function can_waltz(player)
    local abilities = windower.ffxi.get_abilities()
    local recasts = windower.ffxi.get_ability_recasts()
    return abilities ~= nil and recasts ~= nil and
	utils.table.contains(abilities.job_abilities or {}, HEALING_WALTZ) and
	recasts[HEALING_WALTZ_RECAST_ID] == 0 and
	player.vitals.tp >= HEALING_WALTZ_TP
end

-- 今送るコマンドと、治す相手の名前。治さないなら nil
function M.decide(player)
    if player == nil or player.status ~= pstatus.IDLE or
	(ac_move.auto and not ac_move.battle_paused) then  -- 走っている間は唱えられない
	return nil
    end
    local target = nil
    for _, w in ipairs(role.weighted_members()) do
	if w.mob ~= nil and math.sqrt(w.mob.distance) <= CURE_RANGE then
	    target = w
	    break
	end
    end
    if target == nil or ac_move.fighting() then
	return nil
    end
    local t = target.slot == "p0" and "<me>" or "<"..target.slot..">"
    if can_erase(player) then
	return "input /ma イレース "..t, target.name
    elseif can_waltz(player) then
	return "input /ja ヒーリングワルツ "..t, target.name
    end
    return nil
end

-- task が送る時に呼ばれる。積んだ後に治っているかもしれないので、決め直す
task.add_command_handler(CURE_COMMAND, function()
    local c, name = M.decide(windower.ffxi.get_player())
    if c ~= nil then
	io_chat.infof("%s のヘヴィを治す", name)
	command.send(c)
    end
end)

function M.tick(player)
    -- command, delay, duration, period, eachfight
    local t = task.new_task(CURE_COMMAND, 0, 3, 5, false)
    if M.decide(player) ~= nil then
	task.set_task(task.PRIORITY_HIGH, t)
    else
	task.remove_task(task.PRIORITY_HIGH, t)
    end
end

return M
