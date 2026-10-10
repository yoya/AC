--- Job 毎の情報

local M = {}
__AC = __AC or {}
__AC.job = M

local task = require 'task'
local utils = require 'utils'
local aczone = require 'zone'
local contents = require 'contents'
local ac_equip = require 'ac/equip'
local pstatus = require 'player_status'

M.job_table = {
    -- スタンダードジョブ
    WAR = require('job/WAR'), -- 戦士
    MNK = require('job/MNK'), -- モンク
    WHM = require('job/WHM'), -- 白魔導士
    BLM = require('job/BLM'), -- 黒魔道士
    RDM = require('job/RDM'), -- 赤魔道士
    THF = require('job/THF'), -- シーフ
    -- エキストラジョブ
    PLD = require('job/PLD'), -- ナイト
    DRK = require('job/DRK'), -- 暗黒騎士
    BST = require('job/BST'), -- 獣使い
    BRD = require('job/BRD'), -- 吟遊詩人
    RNG = require('job/RNG'), -- 狩人
    -- エクストラジョブ(ジラート)
    SAM = require('job/SAM'), -- 侍
    NIN = require('job/NIN'), -- 忍者
    DRG = require('job/DRG'), -- 竜騎士
    SMN = require('job/SMN'), -- 召喚士
    -- エクストラジョブ(アトルガン)
    BLU = require('job/BLU'), -- 青魔導士
    COR = require('job/COR'), -- コルセア
    PUP = require('job/PUP'), -- からくり士
    -- エクストラジョブ(アルタナ)
    DNC = require('job/DNC'), -- 踊り子
    SCH = require('job/SCH'), -- 学者
    -- エクストラジョブ(アドゥリン)
    GEO = require('job/GEO'), -- 風水士
    RUN = require('job/RUN'), -- 魔導剣士
}

for name, job in pairs(M.job_table) do
    job.parent = M
end

M.tank_jobs = {
    "WAR", "MNK", "PLD", "SAM",
    "RUN"
}

M.melee_jobs = {
    "WAR", "MNK", "THF", "RDM",
    "DRK", "DRG", "SAM",
    "BLU", "COR",
    "PUP", "RUN"
}

M.sorcerer_jobs = {
    "BLM", "RDM", "SCH", "GEO", "DRK"
}

local foods_melee = {'カルボナーラ', 'アラビアータ', '特上スシ', 'ソーススシ'}
local foods_magic = {'フルーツパフェ', 'ペアクレープ'}

local FOOD_STATUS = 251  -- res/buffs.lua [251] 食事

local food_table = {
    WAR = foods_melee,
    MNK = foods_melee,
    BLM = foods_magic,
    RDM = foods_melee,
    PLD = foods_melee,  -- レベル上げ用
    BST = foods_melee,  -- レベル上げ用
    RNG = foods_melee,  -- レベル上げ用
    NIN = foods_melee,
    COR = foods_melee,  -- レベル上げ用
    SCH = foods_magic,
    RUN = foods_melee,  -- レベル上げ用
    GEO = foods_magic,
}

-- https://wiki.ffo.jp/html/33806.html
local need_capacity_points = {
    --{ 200, 15*60/3, 'input /item キャパシティリング <me>', 1 },
    { 200, 2*60*60/4, 'input /item トリゼックリング <me>', 1 },
    --{ 200, 15*60/3, 'input /item ファシリティリング <me>', 1 },
    --{ 200, 2*60*60/4, 'input /item エンドースリング <me>', 1 },
}

-- https://wiki.ffo.jp/html/487.html 専心
local need_experience_points = {
    --{ 200, 15*60/3, 'input /item 皇帝の指輪 <me>', 1 },
    --{ 200, 15*60/3, 'input /item クポフリートリング <me>', 1 },
    --{ 200, 60*60/4, 'input /item アニバーサリリング <me>', 1 },
    { 200, 2*60*60/4, 'input /item エチャドリング <me>', 1 },
    --{ 200, 15*60/3, 'input /item カリバーリング <me>', 1 },
}

function M.tick(player)
    local zone_id = windower.ffxi.get_info().zone
    if aczone.is_city_zone(zone_id) then
	return  -- 街中ではジョブ毎の処理はする事がない。ないよね？
    end
    -- サポ無し ("NON") やモンストロシティ等、job_table に無いジョブがある。
    -- ここで nil を引くと tick 全体が止まるので、ジョブ側の存在から確認する
    local main_job = M.job_table[player.main_job]
    local sub_job = M.job_table[player.sub_job]
    local main_tick = main_job ~= nil and main_job.main_tick or nil
    local sub_tick = sub_job ~= nil and sub_job.sub_tick or nil
    if main_tick ~= nil then
	main_tick(player)
    end
    if sub_tick ~= nil then
	sub_tick(player)
    end
    if contents.type == contents.Leveling then
	M.dothebest(player)  -- レベル上げの時は定期的に本気を出す
    end
    if player.status == pstatus.ENGAGED then
	local food = food_table[player.main_job]
	local food_list = {food}
	if type(food) == "table" then
	    food_list = food
	end
	local fed = false
	for _, id in ipairs(player.buffs or {}) do
	    if id == FOOD_STATUS then
		fed = true
		break
	    end
	end
	if food ~= nil then
	    for i, f in ipairs(food_list) do
		local c = "input /item "..f.." <me>"
		local level = task.PRIORITY_LOW
		-- command, delay, duration, period, eachfight
		local t = task.new_task(c, i*3, 3, 30*60/10, false)
		if fed then
		    -- 食べた後に、候補の残りが積まれたまま走らないように外す
		    task.remove_task(level, t)
		else
		    task.set_task(level, t)
		end
	    end
	end
    end
end

function M.battle_start()
    M.set_attack_equip()
end

function M.chaos_start()
    M.set_chaos_equip()
end

function M.set_attack_equip()
    local player = windower.ffxi.get_player()
    local main_job_obj = M.job_table[player.main_job]
    local attack_equip = main_job_obj ~= nil and main_job_obj.attack_equip or nil
    if attack_equip ~= nil then
	ac_equip.equip_item_by_priority_tree(attack_equip)
    end
end

function M.set_chaos_equip()
    local player = windower.ffxi.get_player()
    local main_job_obj = M.job_table[player.main_job]
    local chaos_equip = main_job_obj ~= nil and main_job_obj.chaos_equip or nil
    if chaos_equip ~= nil then
	ac_equip.equip_item_by_priority_tree(chaos_equip)
    end
end

-- 本気出す
function M.dothebest(player)
        local zone_id = windower.ffxi.get_info().zone
    if aczone.is_city_zone(zone_id) then
	return  -- 街中ではジョブ毎の処理はする事がない。ないよね？
    end
    local main_job = M.job_table[player.main_job]
    local sub_job = M.job_table[player.sub_job]
    local dothebest_sub = sub_job ~= nil and sub_job.dothebest_sub or nil
    if dothebest_sub ~= nil then
	dothebest_sub(player)
    end
    local dothebest_main = main_job ~= nil and main_job.dothebest_main or nil
    if dothebest_main ~= nil then
	dothebest_main(player)
    end
end

-- ジョブ固有の表示 (ac show <name> → job/XXX.lua の M.show_<name>)。
-- job_table に無いジョブや、その表示を持たないジョブなら false を返す
function M.show(player, name, ...)
    if player == nil then
	return false
    end
    local main_job = M.job_table[player.main_job]
    local show = main_job ~= nil and main_job["show_"..name] or nil
    if show == nil then
	return false
    end
    show(player, ...)
    return true
end

-- 戦闘を安全側に倒す状況
function M.need_safety()
    -- print("need_safety")
    -- 醴泉島のかえる
    if aczone.is_near(291, "toad_pond", 120) then
	return true
    end
    -- WKR ボス相手
    local WKR_Zones = contents.wkr.Zones
    local WKR_MobNames = contents.wkr.BossNames
    local zone = windower.ffxi.get_info().zone
    local mob = windower.ffxi.get_mob_by_target("t")
    if mob == nil then
	-- print("job.need_safety: target t mob == nil")
	return false -- 分からないので安全側に倒す
    end
    if utils.table.contains(WKR_Zones, zone) then
	if utils.table.contains(WKR_MobNames, mob.name) then
	    return true
	end
    end
    return false
end

return M
