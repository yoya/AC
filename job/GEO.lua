-- 風水士

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む  -- ボルスターは dothebest_main が羅盤より先に使う
M.sp_abilities = { "ワイデンコンパス" }
-- このファイルの中だけで使う関数。定義 (function 名前) より前で使う所が
-- あるので、先に local で宣言しておく (グローバルにしない)
local geo_release, geo_release_with_contexte, geo_setup, inde_setup

local role_Sorcerer = require 'role/Sorcerer'

local ac_pos = require 'ac/pos'
local ac_move = require 'ac/move'
local role = require 'role'
local task = require 'task'
local pstatus = require 'player_status'

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    { 10, 120, 'input /ma ケアル <p1>', 4, true,
      when = function(_, m) return m.hpp < 75 end },
    { 10, 120, 'input /ma ヘイスト <p2>', 6 },
    { 10,5*60/2, 'input /ja コリメイトファーバー <me>', 6 },
}

function inde_setup(job_rank)
    local GEO_inde = "インデヘイスト"
    local GEO_entrust = "インデデック"
    if job_rank == 2 then
	GEO_inde = "インデフューリー"
	GEO_entrust = "インデスト"
    end
    if M.parent.need_safety() then
	GEO_inde = "インデバリア"  -- 防御up
	if job_rank == 2 then
	    GEO_inde = "インデアトゥーン"  -- 魔回避up
	end
    end
    -- TODO: MB パーティ対応
    --   GEO_inde = "インデフォーカス" -- 魔命 up
    --   GEO_inde = "インデアキュメン" -- 魔攻 up
    -- TODO: 格上の敵対応
    --   GEO_inde = "インデプレサイス" -- 命中up
    local level = task.PRIORITY_LOW
    local c = 'input /ma '..GEO_inde..' <me>'
    -- command, delay, duration, period, eachfight
    local t = task.new_task(c, 2, 7, 180/2, false)
    -- 戦闘開始で硬直してる可能性があるので、3秒待つ
    local done = task.set_task(level, t)
    if done then
	-- io_chat.set_next_color(6)
	-- io_chat.print("インデ展開")
    end
    -- エントラスト TODO:実行可能な時に狙って処理する
    c = 'input /ja エントラスト <me>; wait 2; input /ma '..GEO_entrust..' <p2>'
    -- command, delay, duration, period, eachfight
    t = task.new_task(c, 2, 7, 600, false)
    done = task.set_task(level, t)
    if done then
	-- io_chat.set_next_color(6)
	-- io_chat.print("エントラストインデ展開")
    end
end

function geo_setup(job_rank)
    -- print("geo_setup job_rank:"..job_rank)
    local GEO_geo = "ジオフレイル"  -- 敵の防御down
    if job_rank == 2 then
	GEO_geo = "ジオトーパー" -- 敵の回避率down
    end
    if M.parent.need_safety() then
	GEO_geo = "ジオウィルト"  -- 敵の攻撃力down
	if job_rank == 2 then
	    GEO_geo = "ジオフェイド" -- 敵の魔法攻撃力down
	end
    end
    -- TODO: MB パーティ対応
    --   GEO_geo = "ジオマレーズ" -- 魔防down
    --   GEO_geo = "ジオアトゥーン" -- 魔回避down
    -- TODO: 格上の敵対応
    --   GEO_geo = "ジオトーパー" -- 敵の回避率down
    -- JA を魔法とつなぐと、JA がリキャスト中の間はジオごと捨てられる
    -- (ac/ability)。グローリーブレイズは別タスクにし、使える時だけジオの前に使う
    local c = 'input /ja グローリーブレイズ <me>'
    -- command, delay, duration, period, eachfight
    local t = task.new_task(c, 2, 2, 5, false)
    task.set_task(task.PRIORITY_TOP, t)
    -- 敵にジオが無い時は、強化や他の魔法より先に入れる
    local level = task.PRIORITY_TOP
    c = 'input /ma '..GEO_geo..' <t>'
    -- command, delay, duration, period, eachfight
    t = task.new_task(c, 2, 8, 5, false)
    -- 戦闘開始で硬直してる可能性があるので、3秒待つ
    local done = task.set_task(level, t)
    if done then
	-- io_chat.set_next_color(6)
	-- io_chat.print("ラバン設置します")
    end
end

function geo_release(name)
    local level = task.PRIORITY_MIDDLE
    local c = 'input /ja '..name..' <me>'
    -- command, delay, duration, period, eachfight
    local t = task.new_task(c, 1, 2, 0, false)
    local done = task.set_task(level, t)
    if done then
	-- io_chat.set_next_color(4) -- ピンク
	-- io_chat.print("ラバン消去します")
    end
end

-- 状況に応じて羅盤解除
function geo_release_with_contexte(player, pet, mob)
    local mobpetdist = ac_pos.distance(pet, mob)
    if mobpetdist >= 6 then
	-- 羅盤が戦闘場所から離れてたら消す
	-- io_chat.set_next_color(4) -- ピンク
	-- local pd = math.floor(mobpetdist * 100 + 0.5) / 100;
	-- io_chat.print("羅盤と敵の距離="..pd)
	geo_release("フルサークル")
    elseif player.vitals.mp < 100 then  -- TODO: パーティのMPを考慮
	geo_release("レイディアルアルカナ")
    elseif player.vitals.hp < 300 then  -- TODO: パーティのHPを考慮
	geo_release("メンドハレイション")
    end
end

-- 戦闘を始めたら、なるべく早く敵に関わる一手を入れる。敵にディア、
-- 盾役の味方にケアル、敵にストーンの順で、使えるもの (覚えている・
-- レベル・MP・リキャスト・沈黙) を選ぶ。GEO はディアとケアルを覚えないので、
-- それはサポ白・赤などの時だけ。どれも使えなければ何もしない
-- (交戦中なので battle が近づいて殴る)。敵ごとに 1 回。
-- 敵にジオがかかっていない (羅盤が無いか、敵から 6 以上離れている) 時は、
-- ジオを最優先で入れるので、この一手は出さない
local OPENING_RANGE = 20  -- 魔法の届く距離
local opened_mob_id = nil

local function opening_tick(player, pet, mob)
    if mob == nil or mob.id == opened_mob_id or
	math.sqrt(mob.distance) > OPENING_RANGE then
	return  -- 届かない間は待つ
    end
    opened_mob_id = mob.id
    if pet == nil or ac_pos.distance(pet, mob) >= 6 then
	return  -- ジオを入れる
    end
    local c = nil
    if ac_move.can_cast_spell(23) then
	c = 'input /ma ディア <t>'
    else
	local tank = role.party_tank()
	if tank ~= nil and tank.mob.id ~= player.id and
	    math.sqrt(tank.mob.distance) <= OPENING_RANGE and
	    ac_move.can_cast_spell(1) then
	    c = 'input /ma ケアル '..tank.mob.name
	elseif ac_move.can_cast_spell(159) then
	    c = 'input /ma ストーン <t>'
	end
    end
    if c == nil then
	return
    end
    -- command, delay, duration, period, eachfight
    task.set_task(task.PRIORITY_TOP, task.new_task(c, 0, 4, 0, false))
end

-- 羅盤の有無で使えなくなったタスクを外す。積んだ時と送る時で羅盤の有無が
-- 変わると「羅盤を設置していない/設置しているため、そのコマンドは使えません」
-- になる (Upaupa 12-19: フルサークルの後にサークルエンリッチ等、ジオフレイルで
-- 羅盤が出た後に dothebest が積んだジオトーパー)
local GEO_SPELLS = { "ジオフレイル", "ジオトーパー", "ジオウィルト", "ジオフェイド" }
local LUOPAN_ABILITIES = { "サークルエンリッチ", "エンデュアエマネイト", "デマテリアライズ",
			   "フルサークル", "レイディアルアルカナ", "メンドハレイション",
			   "ライフサイクル" }

local function remove_stale_tasks(pet)
    if pet ~= nil then
	for _, name in ipairs(GEO_SPELLS) do
	    task.remove_task_ex('input /ma '..name..' <t>')
	end
    else
	for _, name in ipairs(LUOPAN_ABILITIES) do
	    task.remove_task_ex('input /ja '..name..' <me>')
	end
    end
end

function M.main_tick(player)
    local job_rank = 1  -- あとで party 情報を元に設定
    local pet = windower.ffxi.get_mob_by_target("pet")
    local mob = windower.ffxi.get_mob_by_target("t")
    remove_stale_tasks(pet)
    if player.status == pstatus.IDLE then -- 待機中
	if pet ~= nil and mob ~= nil then
	    -- 遠く離れたラバンは解除する
	    local mobpetdist = ac_pos.distance(pet, mob)
	    if mobpetdist >= 32 then
		geo_release("フルサークル")
	    end
	end
    elseif player.status == pstatus.ENGAGED then -- 戦闘中
	opening_tick(player, pet, mob)
	inde_setup(job_rank)
	if pet == nil then  -- 羅盤が無い場合
	    geo_setup(job_rank)
	else -- 羅盤がある場合
	    -- 羅盤がいないと使えないので、羅盤が出てから使う
	    local c = 'input /ja サークルエンリッチ <me>'
	    -- command, delay, duration, period, eachfight
	    local t = task.new_task(c, 1, 2, 5, false)
	    task.set_task(task.PRIORITY_MIDDLE, t)
	    if pet ~= nil and mob ~= nil then
		-- 状況に応じて羅盤解除
		geo_release_with_contexte(player, pet, mob)
	    end
	end
	if player.vitals.mp >= 1000 then  -- MP に余裕があれば
	    if role_Sorcerer.main_tick ~= nil then
		role_Sorcerer.main_tick(player)
	    end
	end
    end
end

function M.dothebest_main(player)
    local level = task.PRIORITY_HIGH
    local ja_list = { "ボルスター", "フルサークル" }
    local ti = 1
    for i, ja_name in ipairs(ja_list) do
	local c = "input /ja "..ja_name.." <me>"
	-- command, delay, duration, period, eachfight
	local ta = task.new_task(c, ti, 2, 10, false)
	task.set_task(level, ta)
	ti = ti + 2
    end
    windower.ffxi.run(false)
    geo_setup(1) -- 後で見直す
    geo_setup(2) -- 1 の recast 対策で 2 を実行
    inde_setup(2)
    inde_setup(1)
end

M.attack_equip = {
    main = {
	21070, -- イドリス
	21080, -- イドリス
    },
    sub = {
	26400, -- カルミナス
	26419, -- アムラピシールド
	28658, -- ソーズシールド
    },
    range = {
	21372, -- デュンナ
    },
    neck = {
	25539, -- バグアチャーム+2
    },
    body = {
	23507, -- ＡＺコート+3
	23172, -- ＡＺコート+2
	25787, -- シャマシュローブ
	26969, -- ヴリコダラ  -- FC+5 ケアル回復+
	25719, -- マーリンジュバ
	26945, -- カウントガーブ
	26939, -- ＡＺコート+1
	26952, -- サイクロスベスト 魔攻+25
	26894, -- テルキネシャジュブ
    },
    left_ring = {
	26184, -- スティキニリング+1
	26225, -- メダダリング
    },
    right_ring = {
	26225, -- メダダリング
	26208, -- ジャリリング
	26184, -- スティキニリング+1
	26183, -- スティキニリング
	27553, -- レソネンス
    },
}

M.fc_equip = {
    left_ring = {
	26229, -- レコリング
    }
}

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 50, 60, 'input /ja エンデュアエマネイト <me>', 0, when = role.when_pet },
    { 50, 60, 'input /ja デマテリアライズ <me>', 0, when = role.when_pet },
    { 100, 30, 'input /ma アスピルIII <t>', 3, when = role.when_low_mp },
})

return M
