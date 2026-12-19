-- 黒魔道士

local role = require 'role'

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { "魔力の泉", "サテルソーサリー" }

local utils = require 'utils'
local task = require 'task'
local role_Sorcerer = require 'role/Sorcerer'
local ac_party = require 'ac/party'
local pstatus = require 'player_status'

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    -- スキル上げ
    --- 精霊スキル
    -- { 500, 10, 'input /ma ストーン <t>', 3 },
    -- { 10, 10, 'input /ma ファイア <t>', 4 },
    -- { 10, 10, 'input /ma ブリザド <t>', 4 },
    -- { 10, 10, 'input /ma サンダー <t>', 4 },
    -- { 10, 10, 'input /ma ブリザドII <t>', 4 },
    -- { 10, 10, 'input /ma サンダーII <t>', 4 },
    --- 暗黒スキル
    --{ 10,10, 'input /ma バイオ <t>', 3 },
    --{ 10,40, 'input /ma ドレイン <t>',  6},
    --{ 10,10, 'input /ma スタン <t>', 5 },
    -- { 200,10, 'input /ma アスピル <t>', 2 },
    -- { 200,10, 'input /ma アスピルII <t>', 2 },
    --- 弱体スキル
    -- { 10,10, 'input /ma ディア <t>', 5, true },
    --- 強化スキル
    -- { 100, 180, 'input /ma ショックスパイク <me>', 5 },
}

M.sub_job_prob_table = { }

function M.invoke_magick_debuff(player, magic, onoff, need_mp)
    if player.vitals.mp < need_mp then
	return
    end
    local level = task.PRIORITY_LOW
    local c = 'input /ma '..magic..' <t>'
    -- command, delay, duration, period, eachfight
    local t = task.new_task(c, 1, 5, 90, true)
    if onoff then
	task.set_task(level, t)
    else
	task.remove_task(level, t)
    end
end

function M.main_tick(player)
    if role_Sorcerer.main_tick ~= nil then
	role_Sorcerer.main_tick(player)
    end
    if player.status == pstatus.ENGAGED then -- 戦闘中
	M.invoke_magick_debuff(player, 'バーン', true, 25)
	M.invoke_magick_debuff(player, 'チョーク', true, 25)
	if player.vitals.mp >= 1200 then
	    role_Sorcerer.invoke_magic(2, true, task.PRIORITY_LOW)
	    role_Sorcerer.invoke_magic(3, true, task.PRIORITY_LOW)
	end
    else
	M.invoke_magick_debuff(player, 'バーン', false, 25)
	M.invoke_magick_debuff(player, 'チョーク', false, 25)
	role_Sorcerer.invoke_magic(2, false, task.PRIORITY_LOW)
	role_Sorcerer.invoke_magic(3, false, task.PRIORITY_LOW)
    end
end

function M.sub_tick(player)
    local acjob = M.parent
    if utils.table.contains(acjob.sorcerer_jobs, player.main_job) and
	player.vitals.mp >= 1000 then  -- MP に余裕があれば
	if role_Sorcerer.sub_tick ~= nil then
	    role_Sorcerer.sub_tick(player)
	end
    end
    if utils.table.contains(acjob.tank_jobs, player.main_job) or
	utils.table.contains(acjob.melee_jobs, player.main_job) then
	return  -- 前衛は精霊弱体しない。時間が勿体無い
    end
    if ac_party.count_member( { main_job="BLM" } ) >= 1 or
	ac_party.count_member() == 1 then -- ソロの時も無し
	return  -- 本職に任せる
    end
    if player.status == pstatus.ENGAGED then -- 戦闘中
	M.invoke_magick_debuff(player, 'バーン', true, 25)
	M.invoke_magick_debuff(player, 'チョーク', true, 25)
    else
	M.invoke_magick_debuff(player, 'バーン', false, 25)
	M.invoke_magick_debuff(player, 'チョーク', false, 25)
    end
end

M.attack_equip = {
    body = {
	23445, -- ＳＰコート+3
	23110, -- ＳＰコート+2
	27831, -- ＳＰコート+1
	25787, -- シャマシュローブ
	25719, -- マーリンジュバ
	26952, -- サイクロスベスト 魔攻+25
    },
    left_ring = {
	26184, -- スティキニリング+1
	26208, -- ジャリリング
    },
    right_ring = {
	26225, -- メダダリング
	26208, -- ジャリリング
	26183, -- スティキニリング
	27553, -- レソネンス
    },
}

M.fc_equip = {
    left_ring = {
	26229, -- レコリング
    }
}

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 100, 30, 'input /ma アスピルIII <t>', 3, when = role.when_low_mp },
    { 100, 30, 'input /ma アスピルII <t>', 3, when = role.when_low_mp },
    { 50, 60, 'input /ma スタン <t>', 3, when = role.when_mp },
})

return M
