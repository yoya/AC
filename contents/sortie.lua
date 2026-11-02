-- ソーティ
-- zone id:275 - ラ・カザナル宮外郭〔Ｕ１〕
-- zone id:133 - ラ・カザナル宮外郭〔Ｕ２〕
-- zone id:188 - ラ・カザナル宮外郭〔Ｕ３〕

local M = {}

function M.mob_check(mob, me)
    local ac_pos = require 'ac/pos'
    if mob.valid_target and mob.is_npc and mob.status == 1 then
	if string.contains(m.name, "Chest") or
	    string.contains(m.name, "Casket") or
	    string.contains(m.name, "Coffer") or
	    string.contains(m.name, "Diaphanous Bitzer") then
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
	    iochat.noticef("#### %s found (%d,%d,%d) ####",
			   m.name, m.x, m.y, m.z)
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

function M.tick_sometimes(player) 
    local me = windower.ffxi.get_mob_by_target("me")
    if me == nil then return end
    M.mob_check(player, me)
end
	
return M
