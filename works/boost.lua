-- 開拓応援

local M = {}

local utils = require 'utils'
local runner = require 'runner'
local midangle = utils.angle.midangle

local acmob = require 'mob'
local keyboard = require 'keyboard'
local push_keys = keyboard.push_keys
local io_chat = require 'io/chat'

M.auto = false

local N  = 0
local NE = math.pi * (1/4)
local E  = math.pi * (2/4)
local SE = math.pi * (3/4)
local S  = math.pi
local SW = math.pi * (5/4)
local W  = math.pi * (6/4)
local NW = math.pi * (7/4)

-- 0:喜ぶ 1:泣く 2:驚く 3:悔しむ
-- 4:励ます 5:慌てる 6:照れる 7:気合

local station_worker_boost_table = {
    [263] = { -- ヨルシア森林
	[0] = {S,SW, 6}, [3] = {SW,W, 7},
	[6] = {W,NW, 0}, [9] = {NW,N, 1},
	[12] = {N,NE, 2}, [15] = {NE,E, 3},
	[18] = {E,SE, 4}, [21] = {SE,S, 5},
    },
    [265] = { -- モリマー台地
        [0]  = {SE,S, 4}, [3]  = {S,SW, 5},
        [6]  = {SW,W, 6}, [9]  = {W,NW, 7},
        [12] = {NW,N, 0}, [15] = {N,NE, 1},
        [18] = {NE,E, 2}, [21] = {E,SE, 3},
    },
    [267] = { -- カミール山麓
        [0]  = {W,NW, 4}, [3]  = {NW,N, 5},
        [6]  = {N,NE, 6}, [9]  = {NE,E, 7},
        [12] = {E,SE, 0}, [15] = {SE,S, 1},
        [18] = {S,SW, 2}, [21] = {SW,W, 3},
    },
}

local get_station_worker_boost_info = function(zone)
    local time_table = station_worker_boost_table[zone]
    local time = windower.ffxi.get_info().time
    for t, i in pairs(time_table) do
        if t*60 <= time and time < (t+3)*60 then
            return i
        end
    end
    return nil
end 

function M.turn_to_direction(mob, theta)
    local done = false
    -- 向きをあわせる。1 ステップの回転量が許容誤差を超えると収束しないので上限を設ける
    local turn_deadline = os.time() + 30
    while done == false and M.auto do
	if os.time() > turn_deadline then
	    io_chat.warn("turn_to_direction: 向きが合わないので打ち切る")
	    return false
	end
        utils.left_move(0.005)
        local me_pos = {}
        acmob.get_mob_position(me_pos, "me")
        local dx = me_pos.x - mob.x
        local dy = me_pos.y - mob.y
	local t = math.atan2(dx, dy) - 2*math.pi/32
	-- local t = math.atan2(dx, dy)
        local dt = (theta % (2*math.pi)) - (t % (2*math.pi))
	-- io_chat.print("theta:"..theta.." t:"..t.." dt:"..dt)
        if math.abs(dt) < 2*math.pi/32 then
            done = true
        end
    end
end

local station_worker_function = function(zone, mob)
    M.auto = true
    utils.target_lockon(true)
    local info = get_station_worker_boost_info(zone)
    -- N = 0, E = 3.14*0.5, S = 3.14, W = 3.14*1.5
    local theta = midangle(info[1], info[2])
    io_chat.print("theta: "..theta.." select:"..info[3])
    M.turn_to_direction(mob, theta)
    -- 応援方法を選択する
    push_keys({"enter"})
    runner.wait(2.5)
    if info[3] > 0 then
        for i = 1, info[3] do
	    -- print("select down: "..i.."/"..info[3])
            push_keys({"down"})
            runner.wait(0.2)
        end
    end
    push_keys({"enter"})
    M.auto = false
end

M.station_worker_function = station_worker_function

return M
