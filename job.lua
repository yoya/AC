--- Job 毎の情報

local M = {}
__AC = __AC or {}
__AC.job = M

local task = require 'task'
local utils = require 'utils'
local aczone = require 'zone'
local contents = require 'contents'
local ac_equip = require 'ac/equip'
local acmob = require 'mob'
local command = require 'command'
local pstatus = require 'player_status'
local res = require 'resources'
local acitem = require 'item'
local io_chat = require 'io/chat'
local role = require 'role'
local role_Sleep = require 'role/Sleep'
local role_Weight = require 'role/Weight'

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

-- 食事の名前 => アイテム id。初回に res.items から引く
local food_ids = nil
local food_warned = {}  -- res に無い名前を知らせたか

local function food_id(name)
    if food_ids == nil then
	food_ids = {}
	for id, item in pairs(res.items) do
	    if item.ja ~= nil then
		food_ids[item.ja] = id
	    end
	end
    end
    local id = food_ids[name]
    if id == nil and not food_warned[name] then
	food_warned[name] = true
	io_chat.warnf("食事: %s は res.items に無い名前なので使わない", name)
    end
    return id
end

-- かばんに持っている食事か。持っていない物を /item すると
-- 「コマンドでエラー」になり、3 分ごとに候補の数だけ失敗していた
local function food_in_inventory(name)
    local id = food_id(name)
    return id ~= nil and acitem.inventory_count_by_item_id(id) > 0
end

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

-- ストンスキンは送る時に、学者の章を付けるか決める。章の有無でコマンドを
-- 分けると再使用タイマーが別々になり、着弾前にもう片方を唱えてしまう
local STONESKIN_COMMAND = '//job stoneskin'
-- 敵の最後の攻撃からこの秒数以内は「タゲを取っている」とみなす
local STONESKIN_TARGETED_SEC = 10
local STRATAGEM_RECAST_ID = 231  -- 戦術魔道書 (章) 共通のリキャスト
local STRATAGEM_CHARGE_SEC = 33  -- 1回分のチャージ秒。最短 (ギフト込み) で見て少なめに数える

-- task がコマンドを送る時に呼ばれる。メイン学者で白の補遺がかかっていて、
-- 章が2回分残っていれば、令狸執鼠 (効果時間延長) と女神降臨 (範囲化) を使ってから唱える
local function stoneskin_sent()
    local player = windower.ffxi.get_player()
    local charges = 0
    -- 令狸執鼠の章は Lv55 から
    if player ~= nil and player.main_job == 'SCH' and player.main_job_level >= 55 and
	utils.table.contains(player.buffs or {}, 401) then
	local recasts = windower.ffxi.get_ability_recasts()
	local recast = recasts ~= nil and recasts[STRATAGEM_RECAST_ID] or nil
	if recast ~= nil then
	    -- 最大回数は Lv10/30/50/70/90 で 1〜5。recast は全回復までの秒
	    local max = math.floor((player.main_job_level + 10) / 20)
	    charges = max - math.ceil(recast / STRATAGEM_CHARGE_SEC)
	end
    end
    if charges >= 2 then
	command.send('input /ja 令狸執鼠の章 <me>; wait 1; input /ja 女神降臨の章 <me>; wait 1; '..
		     'input /ma ストンスキン <me>')
    else
	command.send('input /ma ストンスキン <me>')
    end
end

task.add_command_handler(STONESKIN_COMMAND, stoneskin_sent)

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
    role_Sleep.tick(player)
    role_Weight.tick(player)
    -- ストンスキンが使えて、かかっていなければ自分にかける。使えるか = 覚えていて、
    -- メインかサポのレベルが習得レベル以上。学者は白の補遺 (status 401) の時しか
    -- 唱えられないので、それ以外では数えない。移動中に唱え続けないよう、戦闘中か
    -- 敵が近い時だけ (RDM のエン系と同じ)。敵に殴られている (タゲを取っている) 間は、
    -- 唱えてもすぐ消えるので唱えない
    local stoneskin = res.spells[54]  -- かかると status 37
    local spells = windower.ffxi.get_spells()
    local can_stoneskin = false
    if spells ~= nil and spells[54] then
	for _, j in ipairs({
		{ id = player.main_job_id, level = player.main_job_level },
		{ id = player.sub_job_id, level = player.sub_job_level } }) do
	    local need = j.id ~= nil and stoneskin.levels[j.id] or nil
	    if need ~= nil and (j.level or 0) >= need and
		(j.id ~= 20 or utils.table.contains(player.buffs or {}, 401)) then
		can_stoneskin = true
	    end
	end
    end
    -- command, delay, duration, period, eachfight
    local stoneskin_task = task.new_task(STONESKIN_COMMAND, 0, 10, 30, false)
    if can_stoneskin and player.vitals.mp >= stoneskin.mp_cost and
	(player.status == pstatus.IDLE or player.status == pstatus.ENGAGED) and
	not utils.table.contains(player.buffs or {}, 37) and
	acmob.enemy_near(player, 50) and
	not role.targeted(player.id, STONESKIN_TARGETED_SEC) then
	task.set_task(task.PRIORITY_LOW, stoneskin_task)
    else
	task.remove_task(task.PRIORITY_LOW, stoneskin_task)
    end
    if player.status == pstatus.ENGAGED then
	if contents.type == contents.Leveling then
	    M.dothebest(player)  -- レベル上げの時は定期的に本気を出す
	end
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
		if fed or not food_in_inventory(f) then
		    -- 食べた後に、候補の残りが積まれたまま走らないように外す。
		    -- かばんに無い食事も積まない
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

-- SP アビ (2H)。ジョブの M.sp_abilities = { "名前", { "名前", pet = true }, ... } を、
-- 覚えていてリキャストが空いている時だけ積む。<t> の SP は ac_ability.usable
-- の判定を通らないので、ここで確かめないと待ち中に送り続ける。対象は res の
-- targets (敵なら <t>、それ以外は <me>)。pet = true はペットがいる時だけ、
-- when = 関数 は、それが true を返す時だけ
local sp_by_ja = nil
local function queue_sp_abilities(job_obj)
    if job_obj == nil or job_obj.sp_abilities == nil then
	return
    end
    if sp_by_ja == nil then
	sp_by_ja = {}
	for _, a in pairs(res.job_abilities) do
	    if a.ja ~= nil then
		sp_by_ja[a.ja] = a
	    end
	end
    end
    local abilities = windower.ffxi.get_abilities()
    local recasts = windower.ffxi.get_ability_recasts()
    if abilities == nil or abilities.job_abilities == nil or recasts == nil then
	return
    end
    for _, e in ipairs(job_obj.sp_abilities) do
	local name = type(e) == "table" and e[1] or e
	local a = sp_by_ja[name]
	if a ~= nil and utils.table.contains(abilities.job_abilities, a.id) and
	    recasts[a.recast_id] == 0 and
	    (type(e) ~= "table" or not e.pet or
	     windower.ffxi.get_mob_by_target("pet") ~= nil) and
	    (type(e) ~= "table" or e.when == nil or e.when()) then
	    local target = a.targets == 32 and "<t>" or "<me>"
	    -- command, delay, duration, period, eachfight
	    task.set_task(task.PRIORITY_HIGH,
			  task.new_task("input /ja "..name.." "..target, 0, 2, 10, false))
	end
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
    queue_sp_abilities(main_job)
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
