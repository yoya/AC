-- 狩人

local role = require 'role'

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { "イーグルアイ", "オーバーキル" }
-- このファイルの中だけで使う関数。定義 (function 名前) より前で使う所が
-- あるので、先に local で宣言しておく (グローバルにしない)
local invoke_shoot

local task = require 'task'
local pstatus = require 'player_status'

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    { 200, 300, 'input /ja 狙い撃ち <me>', 0 },
    { 100, 60, 'input /ja スカベンジ <me>', 0 },
    { 100, 300, 'input /ja 乱れ撃ち <me>', 0 },
    -- { 100, 180, 'input /ja エンドレスショット <me>', 0 },
    -- エンドレスとリキャスト共有
    { 100, 180, 'input /ja ダブルショット <me>', 0 },
    { 100, 180, 'input /ja カモフラージュ <me>; wait 1; input /ja デコイショット <me>', 0 },
    -- { 100, 180, 'input /ja ホバーショット <me>', 0 }, -- デコイと両立不可
}

M.sub_job_prob_table = {
	{ 200, 300, 'input /ja 狙い撃ち <me>', 0 },
	{ 100, 60, 'input /ja スカベンジ <me>', 0 },
	{ 100, 300, 'input /ja 乱れ撃ち <me>', 0 },
}

function invoke_shoot(onoff)
    local level = task.PRIORITY_LOW  -- 他にやる事ない時は常に shoot
    local c = 'input /shoot <t>'
    -- command, delay, duration, period, eachfight
    local t = task.new_task(c, 0, 2, 3, true)
    if onoff == true then
	task.set_task(level, t)
    else
	task.remove_task(level, t)
    end
end

function M.main_tick(player)
    if player.status == pstatus.ENGAGED then -- 戦闘中
	local items = windower.ffxi.get_items()
	local equipment = items.equipment
	if equipment.range > 0 and equipment.ammo > 0 then
	    invoke_shoot(true)
	else
	    invoke_shoot(false)
	end
    end
end

M.attack_equip = {
    main = {
	21722, -- ドリケナス
    },
    sub = {
	21565, -- トーレット
    },
    body = {
	25791, -- メガナダクウィリ+2
    },
    left_ring = {
	26229, -- レコリング
    },
    right_ring = {
	26212, -- ムンムリング
    }
}

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 50, 60, 'input /ja ベロシティショット <me>', 0 },
    { 50, 60, 'input /ja ホバーショット <me>', 0 },
    { 50, 60, 'input /ja バウンティショット <t>', 0 },
    { 50, 60, 'input /ja エンドレスショット <me>', 0 },
    { 50, 60, 'input /ja ステルスショット <me>', 0 },
})

return M
