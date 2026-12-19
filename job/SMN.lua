-- 召喚士

local role = require 'role'

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { { "アストラルフロウ", pet = true }, "アストラルパッセージ" }

--- local SMN_summon_head = "input /pet 神獣の帰還 <me>; wait 3; "
--- local SMN_summon_tail = "; wait 3; input /pet 神獣の帰還 <me>"
local SMN_summon_head = ""
local SMN_summon_tail = "; wait 3; input /pet 神獣の攻撃 <t>"

M.main_job_prob_table = {
    { 200, 180, 'input /pet 神獣の加護 <me>;', 0 },
    { 200, 30, 'input /pet 神獣の攻撃 <t>;', 0 },
    { 500, 15, 'input /pet 神獣の帰還 <me>;', 0 },
    -- { 50, 1200 / 50, 'input /ma タイタン召喚 <me>; wait 7; input /pet 大地の守り <me>; wait 3; input /pet 神獣の攻撃 <t>;', 15 },
    { 50, 1200 / 20, SMN_summon_head .. 'input /ma イフリート召喚 <me>; wait 7; input /pet 紅蓮の咆哮 <me>; wait 3; input /pet メテオストライク <t>' .. SMN_summon_tail, 15 },
    { 50, 1200 / 10,  SMN_summon_head .. 'input /ma ガルーダ召喚 <me>; wait 7; input /pet ヘイスガII <me>; wait 3; input /pet ウインドブレード <t>' .. SMN_summon_tail, 15 },
    { 50, 1200 / 20,  SMN_summon_head .. 'input /ma シヴァ召喚 <me>; wait 7; input /pet クリスタルブレシング <me>; wait 3; input /pet ヘヴンリーストライク <t>' .. SMN_summon_tail, 15 },
    { 50, 1200 / 20,  SMN_summon_head .. 'input /ma フェンリル召喚 <me>; wait 7; input /pet 上弦の唸り <me>; wait 3; input /pet インパクト <t>' .. SMN_summon_tail, 15 },
    { 5, 1200 / 10,  SMN_summon_head .. 'input /ma ケット・シー召喚 <me>; wait 7; input /pet リレイズII <me>' .. SMN_summon_tail, 15 },
    { 1, 1200 / 10,  SMN_summon_head .. 'input /ma ケット・シー召喚 <me>; wait 7; input /pet リレイズII <p1>' .. SMN_summon_tail, 15 },
    { 1, 1200 / 10,  SMN_summon_head .. 'input /ma ケット・シー召喚 <me>; wait 7; input /pet リレイズII <p2>' .. SMN_summon_tail, 15 },
    { 10, 300 / 2,  SMN_summon_head .. 'input /ma 光精霊召喚 <me>; wait 7; input /ja エレメントサイフォン <me>' .. SMN_summon_tail, 15 },
}

-- M.sub_job_prob_table = { }

M.attack_equip = {
    body = {
	26542, -- バヤミローブ+1 (召喚魔法スキル+37)
	26541, -- バヤミローブ (召喚魔法スキル+32)
	23714, -- ヴォルトダブレット (リフレシュ+③)
	26969, -- ヴリコダラジュポン (リフレシュ+2)
	25719, -- マーリンジュバ
    },
    left_ring = {
	26184, -- スティキニリング+1
	26183, -- スティキニリング
    },
    right_ring = {
	26225, -- メダダリング
	26184, -- スティキニリング+1
	26183, -- スティキニリング
    },
}

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 50, 60, 'input /ja アポジー <me>', 0, when = role.when_pet, by_need = true },
    { 50, 60, 'input /ja マナシード <me>', 0, when = role.when_pet, by_need = true },
})

return M
