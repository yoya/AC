-- 魔導剣士

local role = require 'role'
local role_Sorcerer = require 'role/Sorcerer'

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { "E.スフォルツォ", "オディリックサブタ" }

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

-- ルーンは敵の弱点の属性に合わせる。弱点は role/Sorcerer の weak_magic_table
-- (敵の名前 => 弱点の精霊魔法名)。分からない敵は今まで通りスルポール (雷)。
-- 3 つまで重ねる (prob の stack)。別の属性のルーンが残っていても、
-- 新しいルーンが古いものから押し出す
local RUNE_BY_WEAK = {
    ['ファイア'] = 'イグニス', ['ブリザド'] = 'ゲールス', ['エアロ'] = 'フラブラ',
    ['ストーン'] = 'テッルス', ['サンダー'] = 'スルポール', ['ウォータ'] = 'ウンダ',
}
local RUNE_DEFAULT = 'スルポール'

local function rune_for_target()
    local mob = windower.ffxi.get_mob_by_target("t")
    local weak = mob ~= nil and role_Sorcerer.weak_magic_table[mob.name] or nil
    return weak ~= nil and RUNE_BY_WEAK[weak[1]] or RUNE_DEFAULT
end

local function rune_row(name)
    return { 100, 30, 'input /ja '..name..' <me>', 0, stack = 3,
	     when = function() return rune_for_target() == name end }
end

M.main_job_prob_table = {
    { 50, 60, 'input /ja ビベイシャス <me>', 0 },
    rune_row('イグニス'), rune_row('ゲールス'), rune_row('フラブラ'),
    rune_row('テッルス'), rune_row('スルポール'), rune_row('ウンダ'),
    { 100, 60, 'input /ja ヴァリエンス <me>', 0 },
    { 50, 300, 'input /ja ソードプレイ <me>', 0 },
    { 50, 300, 'input /ja バットゥタ <me>', 0 },
    { 10, 300, 'input /ja ワンフォアオール <me>', 0 },
    { 50, 60, 'input /ma リジェネIV <me>', 5},
    { 50, 120, 'input /ma ファランクス <me>', 4},
    { 50, 120, 'input /ma フォイル <me>', 4},
    { 50, 300, 'input /ma クルセード <me>', 4},
    { 100, 30, 'input /ma フラッシュ <t>', 1},
}

M.sub_job_prob_table = {
    { 50, 300, 'input /ja ソードプレイ <me>', 0 },
}

M.attack_equip = {
    body = {
	25786, -- アシェーラハーネス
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
    },
}

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 50, 60, 'input /ja ヴァレション <me>', 0 },
    { 50, 60, 'input /ja フルーグ <me>', 0 },
    { 50, 60, 'input /ja リエモン <me>', 0 },
    { 50, 60, 'input /ja ガンビット <t>', 0 },
    { 50, 60, 'input /ma プロテスIV <me>', 5 },
    { 50, 60, 'input /ma シェルV <me>', 5 },
})

return M
