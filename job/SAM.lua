-- 侍

local role = require 'role'

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { "明鏡止水", "八重霞" }

local role_Melee = require 'role/Melee'

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    { 100, 180, 'input /ja 黙想 <me>', 3,
      when = function(pl) return pl.vitals.tp < 1000 end },
    { 200, 60, 'input /ja 八双 <me>', 3 }, -- 攻撃
    -- { 100, 60, 'input /ja 星眼 <me>', 3 }, -- 防御
    { 100, 180, 'input /ja 先義後利 <me>', 3 },
    { 100, 180, 'input /ja 渾然一体 <t>', 3 },
    { 100, 180, 'input /ja 石火之機 <me>', 3,
      when = function(pl) return pl.vitals.tp >= 1500 end },
}

M.sub_job_prob_table = {
    { 60, 180, 'input /ja 黙想 <me>', 3,
      when = function(pl) return pl.vitals.tp < 1000 end },
    { 200, 60, 'input /ja 八双 <me>', 3 }, -- 攻撃
    -- { 60, 60, 'input /ja 星眼 <me>', 1 }, -- 防御
    { 100, 180, 'input /ja 石火之機 <me>', 1,
      when = function(pl) return pl.vitals.tp >= 1500 end },
}

function M.main_tick(player)
    if role_Melee.main_tick ~= nil then
	role_Melee.main_tick(player)
    end
end

M.attack_equip = {
    main = {
	21952, -- 真斬魔刀
	21980, -- 真斬魔刀
    },
    head = {
	25552, -- 乾闥婆陣鉢改
    },
    body = {
	25785, -- デーゴンブレスト (命中+45 攻+45)
	25767, -- サクロブレスト (命+25 攻+60)
	23798, -- クレパスクラメイル
	25797, -- フラマコラジン+2
    },
    hands = {
	25979, -- 乾闥婆手甲改
    },
    legs = {
	25892, -- 乾闥婆筒袴改
    },
    feet = {
	25959, -- 乾闥婆脛当改
    },
    left_ring = {
	26229,  -- レコリング
	26189,  -- 月明の指輪
	26185,  -- ニックマドゥリング
	26182,  -- シーリチリング+1
	26211,  -- フラマリング
    },
    right_ring = {
	26185,  -- ニックマドゥリング
	26211,  -- フラマリング
	26173,  -- アペートリング
	15543,  -- ラジャスリング
	26182,  -- シーリチリング+1
	26181,  -- シーリチリング
    },
    back = {
	-- 26257, -- スメルトリオマント
    },
}

M.chaos_equip = {
    main = {
	21986, -- 草薙剣 D340
	21985, -- 草薙剣 D323
	21984, -- 草薙剣 D310
	21983, -- 草薙剣 D292
    },
}

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 50, 60, 'input /ja 心眼 <me>', 0 },
    { 50, 30, 'input /ja 峰打ち <t>', 0 },
    { 50, 30, 'input /ja 破魔の刃 <t>', 0 },
    { 50, 60, 'input /ja 葉隠 <me>', 0 },
    { 50, 60, 'input /ja 護摩の守護円 <me>', 0 },
})

return M
