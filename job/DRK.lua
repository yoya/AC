-- 暗黒騎士

local role = require 'role'

local M = {}

local role_Melee = require 'role/Melee'
local task = require 'task'
local role_Sorcerer = require 'role/Sorcerer'

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    { 100, 180-30, 'input /ma エンダークII <me>', 3 },
    { 100, 180, 'input /ma ドレッドスパイク <me>', 3 },
    { 60, 120, 'input /ma ドレインIII <t>', 3 },
    { 100, 120, 'input /ma アブゾースト <t>', 3, true },
    { 100, 120, 'input /ma アブゾバイト <t>', 3, true },
    { 100, 120, 'input /ma アブゾタック <t>', 3, true },
    { 100, 120, 'input /ma アブゾデック <t>', 3, true },
    { 100, 120, 'input /ma アブゾアキュル <t>', 3, true },
    -- { 100, 3000, 'input /ja 暗黒 <me>', 0 },
    -- { 100, 180, 'input /ja コンスームマナ <me>', 0 }, -- MP全部消える
    { 100, 90/2, 'input /ja レッドデリリアム <me>', 0 },
    -- 盾では無理
    -- { 100, 3000/2, 'input /ja ラストリゾート <me>', 0 }, -- 盾では無理
    -- { 100, 3000/2, 'input /ja ディアボリクアイ <me>', 0 },
}

M.sub_job_prob_table = {
    { 100, 3000, 'input /ja ラストリゾート <me>', 0 },
    { 100, 3000, 'input /ja 暗黒 <me>', 0 },
}

function M.main_tick(player)
    if role_Melee.main_tick ~= nil then
	role_Melee.main_tick(player)
    end
    if role_Sorcerer.main_tick ~= nil then
	role_Sorcerer.main_tick(player)
    end
end

function M.dothebest_main(player)
    local level = task.PRIORITY_HIGH
    local ja_list = { "ソールエンスレーヴ", "ディアボリクアイ",
		      "ラストリゾート", "暗黒", "ブラッドウェポン" }
    for i, ja_name in ipairs(ja_list) do
	local c = "input /ja "..ja_name.." <me>"
	-- command, delay, duration, period, eachfight
	local t = task.new_task(c, (i-1)*2, 2, 10, false)
	task.set_task(level, t)
    end
end

M.attack_equip = {
    main = {
	21830, -- ドレパナム
	18566, -- クレパスクラサイズ
	21674, -- ナンダカ
    },
    head = {
	23797, -- クレパスクラヘルム 命中+20 攻撃+60
	25569, -- フラマツッケット+2
	25641, -- バロラスマスク
    },
    body = {
	25766, -- フロプトブレスト (命中+47 攻+53)
	25785, -- デーゴンブレスト (命中+45 攻+45)
	25767, -- サクロブレスト (命+25 攻+60)
	23798, -- クレパスクラメイル (命+20 攻+55)
	25730, -- ンジンガキュイラス (攻+55)
	25797, -- フラマコラジン+2
	25717, -- バロラスメイル
    },
    hands = {
	25835, -- フラママノポラ+2
	27139, -- バロラスミトン
    },
    legs = {
	25886, -- フラマディル+2
	25841, -- バロラスホーズ
    },
    feet = {
	25953, -- フラマガンビエラ+2
	27495, -- バロラスグリーヴ
    },
    left_ring = {
	26229, -- レコリング
	26190, -- 月光の指輪
	26189, -- 月明の指輪
	26185, -- ニックマドゥリング
	26182, -- シーリチリング
	26211, -- フラマリング
    },
    right_ring = {
	26185, -- ニックマドゥリング
	26173, -- アペートリング
	15543, -- ラジャスリング
	26182, -- シーリチリング+1
	26211, -- フラマリング
	28579, -- カッヤレスリング
	28575, -- チョージバンド -- 攻+14
	26181, -- シーリチリング
    },
}

M.chaos_equip = {
    main = {
	21649, -- ヘルヘイム D336
	21653, -- ヘルヘイム D318
	21652, -- ヘルヘイム D306
	21651, -- ヘルヘイム D288
    },
}

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 50, 60, 'input /ja アルケインサークル <me>', 0 },
    { 50, 30, 'input /ja ウェポンバッシュ <t>', 0 },
    { 50, 30, 'input /ja アルケインクレスト <t>', 0 },
    { 50, 60, 'input /ma アブゾアトリ <t>', 3, when = role.when_mp },
})

return M

