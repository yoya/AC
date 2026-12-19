-- 白魔道士

local role_Healer = require 'role/Healer'
local task = require 'task'
local role = require 'role'
local pstatus = require 'player_status'

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { "女神の祝福", "女神の羽衣" }

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    -- { 100, 120, 'input /ma ディア <t>', 3, true },
    --{ 100, 120, 'input /ma ディアII <t>', 3, true  },
    --{ 100, 120, 'input /ma スロウ <t>', 3, true },
    --{ 100, 120, 'input /ma パライズ <t>', 3, true },
    -- { 100, 120, 'input /ma アドル <t>', 3, true },
    { 50, 300-100, 'input /ma アディデック <me>', 5 },
    -- { 100, 180, 'input /ma オースピス <me>', 1 },
    { 50, 600-300, 'input /ma バウォタラ <me>', 1 },
    { 100, 120, 'input /ma リジェネIV <p1>', 6 },
    { 100, 120, 'input /ma リジェネIV <p2>', 6 },
    { 100, 120, 'input /ma リジェネIV <p3>', 6 },
    { 100, 120, 'input /ma ヘイスト <p1>', 6 },
    { 100, 120, 'input /ma ヘイスト <p2>', 6 },
    { 100, 120, 'input /ma ヘイスト <p3>', 6 },
    { 100, 180, 'input /ja ハートオブソラス <me>', 0 },
    -- { 100, 600, 'input /ja 女神の聖域 <me>', 0 },
    { 10, 300, 'input /ma リレイズIV <me>', 0 },
    { 500, 60, 'input /ma ケアル <p1>', 3,
      when = function(_, m) return m.hpp < 75 end },
    -- { 500, 60, 'input /ma ケアル <p2>', 3 },
    -- { 200, 60, 'input /ma ケアルII <p1>', 3 },
    { 10, 300, 'input /ma ブリンク <me>', 5,
      when = role.blink_when },
    -- 神聖魔法スキル上げ
    --{ 10, 15, 'input /ma バニシュ <t>', 2 },
    --{ 10, 30, 'input /ma バニシュII <t>', 2.5 },
    --{ 10, 45, 'input /ma バニシュIII <t>', 3 },
    --{ 10, 60, 'input /ma ホーリー <t>', 3 },
    { 10, 60, 'input /ma ホーリーII <t>', 3,
      when = function(pl) return pl.vitals.mpp >= 70 end },
    { 200, 600/2, 'input /ja デヴォーション <p2>', 0,
      when = function(pl, m) return m.mpp < 50 and pl.vitals.hpp >= 50 end },
}

M.sub_job_prob_table = {
    { 5, 600-60, 'input /ma アクアベール <me>', 7},
    { 5, 300-30, 'input /ma ブリンク <me>', 7,
      when = role.blink_when },
    { 100, 120-30, 'input /ma ヘイスト <p1>', 6 },
}

function M.main_tick(player)
    if player.status == pstatus.ENGAGED and player.vitals.hp < 300 then  -- 女神の祝福
	local c = "input /ja 女神の祝福 <me>"
	task.set_task_simple(c, 0, 2)
    end
    if role_Healer.main_tick ~= nil then
	role_Healer.main_tick(player)
    end
end

function M.sub_tick(player)
    if role_Healer.sub_tick ~= nil then
	role_Healer.sub_tick(player)
    end
end

M.attack_equip = {
    body = {
	23154, -- ＥＢブリオー+2
	26969, -- ヴリコダラジュポン (ケアル装備)
	23768, -- ニャメメイル
	25787, -- シャマシュローブ
	26894, -- テルキネシャジュブ
    },
    left_ring = {
	26184,  -- スティキニリング+1
	26225,  -- メダダリング
    },
    right_ring = {
	26225,  -- メダダリング
	26183,  -- スティキニリング
    },
}

M.fc_equip = {
    left_ring = {
	26229, -- レコリング
    }
}

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 500, 10, 'input /ma ケアルガIV <me>', 4, when = role.when_party_hurt },
    { 500, 10, 'input /ma ケアルガIII <me>', 4, when = role.when_party_hurt },
    { 500, 10, 'input /ma ケアルガII <me>', 4, when = role.when_party_hurt },
    { 500, 10, 'input /ma ケアルガ <me>', 4, when = role.when_party_hurt },
    { 100, 30, 'input /ja マーター <p1>', 0, when = function(pl, m) return m.hpp > 0 and m.hpp < 30 and (pl.vitals.hpp or 0) >= 75 end },
    { 50, 60, 'input /ma プロテアV <me>', 5 },
    { 50, 60, 'input /ma シェルラV <me>', 5 },
    { 50, 60, 'input /ma オースピス <me>', 5 },
    { 50, 60, 'input /ja 女神の聖域 <me>', 0 },
    { 50, 30, 'input /ma パライズ <t>', 3, when = role.when_mp },
    { 50, 30, 'input /ma スロウ <t>', 3, when = role.when_mp },
    { 50, 30, 'input /ma サイレス <t>', 3, when = role.when_mp },
    { 50, 30, 'input /ma ディアII <t>', 3, when = role.when_mp },
    { 10, 60, 'input /ma バニシュII <t>', 3, when = role.when_mp },
})
role.append_rows(M.main_job_prob_table, role.status_cure_rows(500))
role.append_rows(M.main_job_prob_table, role.raise_rows(500, "アレイズ"))
role.append_rows(M.main_job_prob_table, role.raise_rows(500, "レイズIII"))
role.append_rows(M.main_job_prob_table, role.heal_rows(500, "ケアルVI"))
role.append_rows(M.main_job_prob_table, role.heal_rows(500, "ケアルV"))

return M
