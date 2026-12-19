-- 踊り子

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { "トランス", "グランドパー" }

local role_Healer = require 'role/Healer'
local role_Melee = require 'role/Melee'
local actask = require 'task'

M.main_job_prob_table = {
    {50, 90, 'input /ja ヘイストサンバ <me>', 0 },
    {50, 90, 'input /ja ドレインサンバII <me>', 0 },
    {100, 60, 'input /ja B.フラリッシュ <me>', 0 },
    {100, 90, 'input /ja C.フラリッシュ <me>', 0 },
    {100, 90, 'input /ja S.フラリッシュ <me>', 0 },
    {100, 90, 'input /ja T.フラリッシュ <me>', 0 },
    {100, 5*3, 'input /ja クイックステップ <t>', 0},
    {100, 5*3, 'input /ja ボックスステップ <t>', 0},
    {100, 5*3, 'input /ja フェザーステップ <t>', 0},
}

M.sub_job_prob_table = {
    {50, 90, 'input /ja ヘイストサンバ <me>', 0 },
    {50, 90, 'input /ja ドレインサンバII <me>', 0 },
}

function M.main_tick(player)
    if role_Melee.main_tick ~= nil then
	role_Melee.main_tick(player)
    end
    local level = actask.PRIORITY_LOW
    local c_a = 'input /ja 剣の舞い <me>'
    local c_d = 'input /ja 扇の舞い <me>'
    -- command, delay, duration, period, eachfight
    local t_a = actask.new_task(c_a, 2, 2, 60*3+1, false)
    local t_d = actask.new_task(c_d, 2, 2, 60*3+1, false)
    if not M.parent.need_safety() then
	actask.set_task(level, t_a)
	actask.remove_task(level, t_d)
    else
	actask.remove_task(level, t_a)
	actask.set_task(level, t_d)
    end
end

function M.sub_tick(player)
    if role_Healer.sub_tick ~= nil then
	role_Healer.sub_tick(player)
    end
end

M.attack_equip = {
    main = {
	21565, -- トーレット
    },
    sub = {
	21565, -- トーレット
	21585, -- クレパスクラナイフ
    },
    head = {
	23732, -- マリグナスシャポー
	25642, -- ヘルクリアヘルム
    },
    body = {
	25786, -- アシェーラハーネス
	23733, -- マリグナスタバード
	25791, -- メガナダクウィリ+2
	25718, -- ヘルクリアベスト
	23768, -- ニャメメイル
    },
    hands = {
	23734, -- マリグナスグローブ
    },
    legs = {
	23735, -- マリグナスタイツ
    },
    feet = {
	23736, -- マリグナスブーツ
    },
    left_ring = {
	26229, -- レコリング
	10772, -- ペトロフリング
	15543, -- ラジャスリング
	26182, -- シーリチリング+1
    },
    right_ring = {
	26175, -- ヘタイロイリング
	26186, -- イラブラットリング
	26212, -- ムンムリング
	15543, -- ラジャスリング
	26182, -- シーリチリング+1
	26181, -- シーリチリング
    },
    
}

M.chaos_equip = {
    main = {
	21590,-- ンプガンドリング D137
	21589,-- ンプガンドリング D130
	21588,-- ンプガンドリング D124
	21587,-- ンプガンドリング D117
    },
}

return M
