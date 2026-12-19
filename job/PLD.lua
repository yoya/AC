-- ナイト

local role = require 'role'

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { "インビンシブル", "インターヴィーン" }

local command = require 'command'
local io_chat = require 'io/chat'
local role_Healer = require 'role/Healer'
local pstatus = require 'player_status'
local ac_ability = require 'ac/ability'

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    { 200, 45, 'input /ma フラッシュ <t>', 1 },
    -- { 100, 60, 'input /ma ホーリーII <t>', 2 },
    { 100, 180, 'input /ma リアクト <me>', 4 },
    { 100, 300-10, 'input /ma クルセード <me>', 4 },
    { 40, 60, 'input /ma ケアルIII <me>', 3, when = role.when_self_hurt },
    { 100, 180, 'input /ja ランパート <me>; wait 1; input /ja マジェスティ <me>; wait 1; input /ma ケアルIII <me>', 7 },
    { 100, 180-10, 'input /ma エンライトII <me>', 3 },
    { 100, 180-10, 'input /ma エンライト <me>', 3 },
    { 100, 600, 'input /ja フィールティ <me>', 0 },
    { 100, 300, 'input /ja センチネル <me>', 0 },
    { 100, 300, 'input /ja パリセード <me>', 0 },
    { 100, 180, 'input /ja かばう <p1>', 0 },
}

M.sub_job_prob_table = {
    { 200, 45, 'input /ma フラッシュ <t>', 1 },
    { 100, 300, 'input /ja センチネル <me>', 0 },
    { 100, 180, 'input /ja かばう <p1>', 0 },
}

function M.main_tick(player)
    if player.status == pstatus.ENGAGED then -- 戦闘中
	local hp = player.vitals.hp
	local c_invincible = "input /ja インビンシブル <me>"
	if hp < 300 and ac_ability.usable(c_invincible) then
	    io_chat.set_next_color(3)
	    io_chat.printf("HP: %d < 300 => インビンシブル", hp)
	    command.send(c_invincible)
	end
	if role_Healer.main_tick ~= nil then
	    role_Healer.main_tick(player)
	end
    end
end

M.attack_equip = {
    head = {
	23797, -- クレパスクラヘルム 命中+20 攻撃+60
	25569, -- フラマツッケット+2
	25641, -- バロラスマスク
    },
    body = {
	25766, -- フロプトブレスト (命中+47 攻+53)
	25785, -- デーゴンブレスト
	25767, -- サクロブレスト (命+25 攻+60)
	23798, -- クレパスクラメイル (命+20 攻+55)
	25730, -- ンジンガキュイラス (攻+55)
	25797, -- フラマコラジン+2
	25717, -- バロラスメイル
    },
    left_ring = {
	26229, -- レコリング
	26189, -- 月明の指輪
	26190, -- 月光の指輪
	26211, -- フラマリング
	26182, -- シーリチリング+1
    },
    right_ring = {
	26173, -- アペートリング
	26211, -- フラマリング
	15543, -- ラジャスリング
	26182, -- シーリチリング+1
	26190, -- 月光の指輪
    }
}

M.fc_equip = {
    left_ring = {
	26229, -- レコリング
    }
}

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 50, 60, 'input /ja ホーリーサークル <me>', 0 },
    { 50, 30, 'input /ja シールドバッシュ <t>', 0 },
    { 50, 60, 'input /ja シバルリー <me>', 0, when = function(pl) return (pl.vitals.mpp or 100) < 50 and pl.vitals.tp >= 1000 end },
    { 50, 60, 'input /ja 神聖の印 <me>', 0 },
    { 50, 60, 'input /ma プロテスV <me>', 5 },
    { 50, 60, 'input /ma シェルIV <me>', 5 },
})

return M
