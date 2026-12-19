-- 獣使い

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { { "使い魔", pet = true }, { "アンリーシュ", pet = true } }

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
return M
