-- ソーティ
-- zone id:275 - ラ・カザナル宮外郭〔Ｕ１〕
-- zone id:133 - ラ・カザナル宮外郭〔Ｕ２〕
-- zone id:189 - ラ・カザナル宮外郭〔Ｕ３〕

local M = {}

-- mob が探している宝箱などか
function M.mob_found(mob, me)
    local ac_pos = require 'ac/pos'
    if mob.valid_target and mob.is_npc and mob.status == 1 then
	if string.contains(mob.name, "Chest") or
	    string.contains(mob.name, "Casket") or
	    string.contains(mob.name, "Coffer") or
	    string.contains(mob.name, "Diaphanous Bitzer") then
	    if ac_pos.distance(mob, me) < 100 then
		return true
	    end
	end
    end
    return false
end

function M.mob_check(player, me)
    local io_chat = require 'io/chat'
    local mob_arr = windower.ffxi.get_mob_array()
    for i, mob in pairs(mob_arr) do
	if M.mob_found(mob, me) then
	    io_chat.noticef("#### %s found (%d,%d,%d) ####",
			    mob.name, mob.x, mob.y, mob.z)
	end
    end
end

local prev_time = os.time()

M.TICK_SOMETHIMES_PERIOD = 5  -- 5秒に1度

function M.tick(player)
    local now = os.time()
    if M.TICK_SOMETHIMES_PERIOD < (now - prev_time) then
	M.tick_sometimes(player)
	prev_time = prev_time + M.TICK_SOMETHIMES_PERIOD
    end
end

-- 近くに Chest が出たら、戦闘が終わって落ち着いてから触りに行く
local CHEST_RANGE = 25       -- これより遠い Chest は触りに行かない (壁越しを避ける)
local CALM_SEC = 10          -- 誰も敵に殴られていない秒数
local CHEST_RUN_SEC = 15     -- Chest まで走る上限
local CHEST_TOUCH_DIST = 3   -- ここまで近づいてから触る
local chest_tried = {}       -- 触りに行った Chest の id。1つにつき1回だけ

-- 自分と PT メンバーの誰も、CALM_SEC 秒以内に敵に殴られていない
local function calm(player)
    local role = require 'role'
    local party = windower.ffxi.get_party()
    for i = 0, 5 do
	local member = party and party["p"..i]
	if member ~= nil and member.id ~= nil and role.targeted(member.id, CALM_SEC) then
	    return false
	end
    end
    local pstatus = require 'player_status'
    return player.status == pstatus.IDLE  -- 交戦・イベント中でない
end

local function nearest_chest(me)
    local ac_pos = require 'ac/pos'
    local best, best_d = nil, CHEST_RANGE
    for _, mob in pairs(windower.ffxi.get_mob_array()) do
	if not chest_tried[mob.id] and M.mob_found(mob, me) and
	    string.contains(mob.name, "Chest") then
	    local d = ac_pos.distance(mob, me)
	    if d < best_d then
		best, best_d = mob, d
	    end
	end
    end
    return best
end

local function touch_chest(chest)
    local runner = require 'runner'
    local ac_move = require 'ac/move'
    local ac_pos = require 'ac/pos'
    local io_chat = require 'io/chat'
    chest_tried[chest.id] = true
    io_chat.noticef("sortie: %s を触りに行く", chest.name)
    -- 他の処理が体を動かさないよう、中断不可のジョブとして走る
    runner.start("sortie chest", function()
	-- action_touch は ac_move.auto の間だけ標的を合わせ続ける
	ac_move.auto = true
	local deadline = os.time() + CHEST_RUN_SEC
	while os.time() < deadline do
	    local me = windower.ffxi.get_mob_by_target("me")
	    local m = windower.ffxi.get_mob_by_id(chest.id)
	    if me == nil or m == nil or not m.valid_target then
		break
	    end
	    if ac_pos.distance(m, me) <= CHEST_TOUCH_DIST then
		break
	    end
	    ac_move.run_to_mob(m)
	    runner.wait(0.2)
	end
	windower.ffxi.run(false)
	local m = windower.ffxi.get_mob_by_id(chest.id)
	if m ~= nil and m.valid_target then
	    ac_move.action_touch(chest.name)
	else
	    io_chat.infof("sortie: %s が無くなったので触らない", chest.name)
	end
	ac_move.auto = false
    end, {interruptible = false})
end

function M.tick_sometimes(player) 
    local me = windower.ffxi.get_mob_by_target("me")
    if me == nil then return end
    M.mob_check(player, me)
    local runner = require 'runner'
    local ac_move = require 'ac/move'
    -- ルートで移動中や、他のジョブが走っている間は割り込まない
    if ac_move.auto or runner.busy() or not calm(player) then
	return
    end
    local chest = nearest_chest(me)
    if chest ~= nil then
	touch_chest(chest)
    end
end
	
return M
