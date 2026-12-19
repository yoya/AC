-- からくり士

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { { "オーバードライヴ", pet = true }, { "ヘディーアーテフィス", pet = true } }

local role = require 'role'
local role_Melee = require 'role/Melee'

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    { 200, 1200, 'input /ja アクティベート <me>', 3, true, when = role.when_no_pet },
    { 100, 60, 'input /ja 応急処置 <me>', 3,
      when = function() local pet = windower.ffxi.get_mob_by_target('pet') return pet ~= nil and pet.hpp < 50 end },
    { 1000, 20, 'input /pet ディプロイ <t>', 3, true },
    { 500, 300, 'input /ja クールダウン <me>', 3 },
    { 200, 90, 'input /pet ファイアマニューバ <me>', 3 },
    { 100, 90, 'input /pet ライトマニューバ <me>', 3 },
}

M.sub_job_prob_table = { }

function M.main_tick(player)
    if role_Melee.main_tick ~= nil then
	role_Melee.main_tick(player)
    end
end

M.attack_equip = {
    head = {
	23732, -- マリグナスシャポー
    },
    body = {
	23733, -- マリグナスタバード
	25718, -- ヘルクリアベスト
    },
    hands = {
	23734, -- マリグナスグローブ
    },
    legs = {
	23735, -- マリグナスタイツ
	23725, -- ヴォルトホーズ
    },
    feet = {
	23736, -- マリグナスブーツ
    },
    left_ring = {
	26229, -- レコリング
	26182, -- シーリチリング+1
    },
    right_ring = {
	26185, -- ニックマドゥリング
	26173, -- アペートリング
	15543, -- ラジャスリング
	26182, -- シーリチリング+1
	26181, -- シーリチリング
	28566, -- ングルベリング --  攻+10
    },
}

return M
