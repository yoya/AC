-- Melee 役。前衛。

local M = {}

local task = require 'task'
local utils = require 'utils'
local acitem = require 'item'

local CARBONARA = 5190   -- res/items.lua [5190] カルボナーラ
local FOOD_STATUS = 251  -- res/buffs.lua [251] 食事
local pstatus = require 'player_status'

function M.main_tick(player)
    if player.status == pstatus.ENGAGED then
	local c = "input /item カルボナーラ <me>"
	local level = task.PRIORITY_LOW
	-- command, delay, duration, period, eachfight
	local t = task.new_task(c, 1, 3, 30*60/10, false)
	-- 食事効果が付いている時と、かばんに無い時は積まない (積んであれば外す)。
	-- 以前は 3 分ごとに必ず積み、「おなかがいっぱい」や「コマンドで
	-- エラー」になっていた (job.lua の食事と同じ判断に揃えた)
	local fed = utils.table.contains(player.buffs or {}, FOOD_STATUS)
	if fed or acitem.inventory_count_by_item_id(CARBONARA) == 0 then
	    task.remove_task(level, t)
	else
	    task.set_task(level, t)
	end
    end
end

return M
