-- 獣使い

local role = require 'role'

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { { "使い魔", pet = true }, { "アンリーシュ", pet = true } }

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    -- { 100, 1200, 'input /ja しょうしゅう <me>', 1 },
    { 100, 120, 'input /pet たたかえ <t>', 1, true },
    -- { 500, 15, 'input /pet センシラブレード <t>', 0 },
}

M.sub_job_prob_table = { }

M.attack_equip = {
    body = {
	23733, -- マリグナスタバード
	25791, -- メガナダクウィリ+2
	23768, -- ニャメメイル
    },
}
-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 50, 60, 'input /ja K.インスティンクト <me>', 0, when = role.when_pet },
    { 50, 60, 'input /pet きばれ <me>', 0 },
    { 50, 60, 'input /pet ふりしぼれ <me>', 0 },
    { 50, 60, 'input /pet ひきつけろ <me>', 0 },
    { 50, 60, 'input /ja フェラルハウル <t>', 0 },
})

return M
