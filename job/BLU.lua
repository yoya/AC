-- 青魔導士

local role = require 'role'

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { "アジュールロー", "N.ウィズドム" }

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    { 100, 90, 'input /ma コクーン <me>', 3 },
    { 100, 60, 'input /ma シンカードリル <t>', 4 },
    { 50, 60*2, 'input /ma いやしの風 <me>', 6, when = role.when_self_hurt },
    { 50, 300, 'input /ma エラチックフラッター <me>', 3 },
}

M.sub_job_prob_table = {
    { 100, 60, 'input /ma コクーン <me>', 5 },
    { 100, 60, 'input /ma ガイストウォール <me>', 5 },
    { 100, 60, 'input /ma いやしの風 <me>', 5, when = role.when_self_hurt },
    { 100, 60, 'input /ma シープソング <me>', 5 },
}

M.attack_equip = {
    head = {
	23435, -- ＨＳカヴク+3
	23100, -- ＨＳカヴク+2
	23732, -- マリグナスシャポー
    },
    body = {
	23502, -- ＨＳミンタン+3
	23167, -- ＨＳミンタン+2
	23733, -- マリグナスタバード
    },
    hands = {
	23569, -- ＨＳバズバンド+3
	23234, -- ＨＳバズバンド+2
	23734, -- マリグナスグローブ
    },
    legs = {
	23636, -- ＨＳタイト+3
	23301, -- ＨＳタイト+2
	23735, -- マリグナスタイツ
	23725, -- ヴォルトホーズ
    },
    feet = {
	23703, -- ＨＳバシュマク+3
	23368, -- ＨＳバシュマク+2
	23736, -- マリグナスブーツ
    },
    left_ring = {
	26229, -- レコリング
	10772, -- ペトロフリング
	26190, -- 月光の指輪
	26189, -- 月明の指輪
	26182, -- シーリチリング+1
    },
    right_ring = {
	26186, -- イラブラットリング
	26173, -- アペートリング
	15543, -- ラジャスリング
	26182, -- シーリチリング+1
	26181, -- シーリチリング
    },
}

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 50, 60, 'input /ma マイティガード <me>', 5 },
    { 50, 60, 'input /ma 牙門 <me>', 4 },
    { 5, 60, 'input /ma オカルテーション <me>', 5, when = role.blink_when },
    { 100, 30, 'input /ma マジックフルーツ <me>', 4, when = role.when_self_hurt },
})

return M
