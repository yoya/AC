-- 竜騎士

local role = require 'role'

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
-- 竜剣はワイバーンを取り込んで消すので、すぐ呼び直せる時 (コールワイバーンの
-- リキャスト recast_id=163 が空いている時) だけ使う
local function call_wyvern_ready()
    local recasts = windower.ffxi.get_ability_recasts()
    return recasts ~= nil and recasts[163] == 0
end
M.sp_abilities = { { "竜剣", pet = true, when = call_wyvern_ready }, "フライハイ" }

local actask = require 'task'
local ac_equip = require 'ac/equip'
local pstatus = require 'player_status'

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    { 10, 60*20, 'input /ja コールワイバーン <me>', 2, when = role.when_no_pet },
    { 10, 60*1, 'input /ja ジャンプ <t>', 2 },
    { 10, 60*1.5, 'input /ja スピリットリンク <me>', 2, when = role.when_pet },
    { 10, 60*2, 'input /ja ハイジャンプ <t>', 2 },
    { 10, 60*3, 'input /ja スーパージャンプ <t>', 2 },
    { 10, 60*3, 'input /ja スピリットボンド <me>', 2, when = role.when_pet },
    { 10, 60*5, 'input /ja ディープブリージング <me>', 2, when = role.when_pet },
    { 10, 60, 'input /ja スピリットジャンプ <t>', 2 },
    { 10, 60*2, 'input /ja ソウルジャンプ <t>', 2 },
}

M.sub_job_prob_table = {
    { 10, 60*1, 'input /ja ジャンプ <t>', 2 },
    { 10, 60*2, 'input /ja ハイジャンプ <t>', 2 },
}

function M.main_tick(player)
    local c_angon = 'input /ja アンゴン <t>'
    if player.status == pstatus.ENGAGED then
	-- アンゴンを装備している時に使用する
	local item_id = ac_equip.equip_item_by_slot_name("ammo")
	if item_id == 18259 then  -- アンゴン
	    actask.set_task_simple(c_angon, 1, 60*3)
	end
    else
	actask.remove_task_simple(c_angon)
    end
end
M.attack_equip = {
    left_ring = {
	26229, -- レコリング
	26190, -- 月光の指輪
	26189, -- 月明の指輪
	26185, -- ニックマドゥリング
	26182, -- シーリチリング
	26211, -- フラマリング
    },
    head = {
	23797, -- クレパスクラヘルム 命中+20 攻撃+60
	25569, -- フラマツッケット+2
	25641, -- バロラスマスク
    },
    body = {
	25766, -- フロプトブレスト (命中+47 攻+53)
	25785, -- デーゴンブレスト (命中+45 攻+45)a
	25767, -- サクロブレスト (命+25 攻+60)
	23798, -- クレパスクラメイル (命+20 攻+55)
	25730, -- ンジンガキュイラス (攻+55)
	25797, -- フラマコラジン+2
    },
    right_ring = {
	26185, -- ニックマドゥリング
	26211, -- フラマリング
	26173, -- アペートリング
	15543, -- ラジャスリング
	26182, -- シーリチリング+1
	28579, -- カッヤレスリング
	28575, -- チョージバンド -- 攻+14
	26181, -- シーリチリング
    }
}

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 50, 60, 'input /ja エンシェントサークル <me>', 0 },
    { 50, 30, 'input /pet スマイトブレス <t>', 0 },
    { 100, 30, 'input /pet レストアブレス <me>', 0, when = role.when_party_hurt },
})

return M
