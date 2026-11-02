local M = {}

local io_chat = require 'io/chat'
local pstatus = require 'player_status'

function M.mob_check(player, me, mob_name, range)
    -- print("M.mob_check", player, me, mob_name, range)
    if range.x1 < me.x and me.x < range.x2 and
	range.y1 < me.y and me.y < range.y2 and
	range.z1 < me.z and me.z < range.z2 then
	local mob_arr = windower.ffxi.get_mob_array()
	for i, m in pairs(mob_arr) do
	    if m.name == mob_name then
		if m.status == pstatus.IDLE then
		    io_chat.notice(mob_name, "ポップ中")
		    local dx = m.x - me.x
		    local dy = m.y - me.y
		    print(dx, dy)
		    if 3*3 < (dx * dx + dy * dy)  then
			windower.ffxi.run(dx, dy)
		    else
			windower.ffxi.run(false)
		    end
		elseif m.status == pstatus.ENGAGED then
		    io_chat.info(mob_name, "戦闘中")
		end
	    end
	end
    end
end


M.essential_mobs = {
    -- アビセア-ウルガラン - Sisyphus
    -- (x=-169,y=286,z=-176)  (x=-297,y=319,z=-176)
    -- (x=-157,y=406,z=-184)  (x=-216,y=398,z=-185)
    --  => x=(-300, -150) y=(288, 405) z=-183, -175)dw
    -- 中心 (x=-210,y=-352,z=-180),
    -- 実際のよさそうな場所。(x=-221,y=318,z=-175)
    -- -194, 371, -178
    { name="Sisyphus", zone=253, range={x1=-300,x2=-150,y1=288,y2=405,z1=-185,z2=-175} },
    --- アビセア-グロウベルグ- Jaculus
    -- 右上 {x=394,y=242,z=-31.9},
    -- {x=271,y=85,z=-51.2}, {x=239,y=190,z=-47.7},
    { name="Jaculus", zone=254, range={x1=-297,x2=-157,y1=-406,y2=-296,z1=-185,z2=-176} },
    -- アビセア-アルテパ - Hazhdiha
    --左上{x=-225,y=-291,z=-2.2}, 右上 {x=-151,y=-306,z=-3.4}
    --左下{x=-255,y=-399,z=-3.1}. 右下 {x=-107,y=-450,z=-3.1},
    { name="Hazhdiha", zone=218, range={x1=-255,x2=-107,y1=-450,y2=-291,z1=-4,z2=-2} },
}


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
    local zone = windower.ffxi.get_info().zone
    if me == nil then return end
    for _, mob in ipairs(M.essential_mobs) do
	if zone == mob.zone then
	    M.mob_check(player, me, mob.name, mob.range)
	end
    end
end

return M
