-- 赤魔導士

local utils = require 'utils'
local task = require 'task'
local role = require 'role'
local role_Healer = require 'role/Healer'
local role_Melee = require 'role/Melee'
local role_Sorcerer = require 'role/Sorcerer'
local ac_party = require 'ac/party'
local ac_buff = require 'ac/buff'
local ac_equip = require 'ac/equip'
local command = require 'command'
local acmob = require 'mob'
local res = require 'resources'

local pstatus = require 'player_status'
local incoming_text = require 'incoming/text'

local M = {}

-- SP アビ (2H)。dothebest (job.lua) が、使える時だけ積む
M.sp_abilities = { "連続魔", "スタイミー" }

-- コンバート。res/job_abilities.lua [83] コンバート (recast_id=49)
local CONVERT_ABILITY_ID = 83
local CONVERT_RECAST_ID = 49
local CONVERT_MP_RATE = 0.5   -- MP がこの割合以下で撃つ
local CONVERT_HP_RATE = 0.8   -- HP↔MP が入れ替わるので、HP に余裕がある時だけ撃つ

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    { 500, 300*2, 'input /ja コンポージャー <me>', 2 },
    -- { 100, 30, 'input /ma ディスペル <t>', 3 },
    --{ 500, 180, 'input /ma ディアIII <t>', 3, true },
    --{ 500, 300, 'input /ma ディストラII <t>', 4, true },
    --{ 500, 120, 'input /ma フラズルII <t>', 4, true },
    { 100, 180*3, 'input /ma ストライII <me>', 4 },
    { 100, 300*3, 'input /ma ゲインデック <me>', 4 },
    { 100, 150*3, 'input /ma リフレシュIII <me>', 4 },
    --{ 100, 150, 'input /ma リフレシュIII <p2>', 4 },
    --{ 100, 150, 'input /ma リフレシュIII <p3>', 4 },
    --{ 100, 180, 'input /ma エンサンダーII <me>', 4 },
    -- { 100, 180, 'input /ma エンストーンII <me>', 4 },
    { 100, 180*3, 'input /ma ヘイストII <me>', 3 },
    { 100, 180, 'input /ma ヘイストII <p1>', 3 },
    { 100, 180, 'input /ma ヘイストII <p2>', 3 },
    { 100, 180, 'input /ma ヘイストII <p3>', 3 },
    { 100, 60*4-20, 'input /ma ファランクスII <p1>', 3 },
    { 5, 600, 'input /ma アクアベール <me>', 5},
    { 5, 300, 'input /ma ブリンク <me>', 5,
      when = role.blink_when },
}

M.sub_job_prob_table = {
--[[
    { 10, 60, 'input /ma ケアル <p1>', 3,
      when = function(_, m) return m.hpp < 75 end },
    -- { 5, 600-60, 'input /ma アクアベール <me>', 5},
    { 100, 300, 'input /ma ブリンク <me>', 5,
      when = role.blink_when },
    { 100, 300-10, 'input /ma リフレシュ <me>', 5},
    { 100, 300-10, 'input /ma リフレシュ <p2>', 5},
    -- { 500, 120, 'input /ma ディアII <t>', 4, true },
    -- { 500, 120, 'input /ma ディストラ <t>', 5, true },
    -- { 500, 120, 'input /ma フラズル <t>', 5, true },
    { 100, 120-10, 'input /ma ヘイスト <p1>', 4 },
    { 100, 120-10, 'input /ma ヘイスト <p2>', 4 },
--]]
    { 10, 120-30, 'input /ma ヘイスト <p1>', 7 },
    { 10, 120-30, 'input /ma ヘイスト <p3>', 7 },
}

-- アビリティの残りリキャスト秒。取れない時は nil。
-- nil の時はどの分岐も「使えない」側に倒れる
local function ability_recast(recast_id)
    local recasts = windower.ffxi.get_ability_recasts()
    return recasts ~= nil and recasts[recast_id] or nil
end

-- コンバートを覚えているか。サポ RDM が40未満の時、
-- get_ability_recasts は 0 (使える) を返し得るので、こちらでも確かめる
local function has_convert()
    local abilities = windower.ffxi.get_abilities()
    if abilities == nil or abilities.job_abilities == nil then
	return false
    end
    for _, id in ipairs(abilities.job_abilities) do
	if id == CONVERT_ABILITY_ID then
	    return true
	end
    end
    return false
end

-- MP が減っていて、HP に余裕があり、リキャストが空いている時にコンバート
local function convert_tick(player)
    local v = player.vitals
    if v == nil or v.max_mp == nil or v.max_mp <= 0 then
	return
    end
    if v.mp > v.max_mp * CONVERT_MP_RATE then
	return
    end
    if v.max_hp == nil or v.max_hp <= 0 then
	return  -- max_hp が 0 だと HP 0 でも下の判定を素通りする
    end
    if v.hp < v.max_hp * CONVERT_HP_RATE then
	return
    end
    if not has_convert() then
	return
    end
    local recast = ability_recast(CONVERT_RECAST_ID)
    if recast == nil or recast > 0 then
	return
    end
    -- command, delay, duration, period, eachfight
    task.set_task(task.PRIORITY_MIDDLE,
		  task.new_task('input /ja コンバート <me>', 0, 2, 10, false))
end

-- エン系。残りが切れかけたら唱え、詠唱中だけ強化スキル装束に着替える
local ENSPELL_COMMAND = '//rdm enspell'
-- 属性 (res/elements の id) => エン系の名前と status id (I, II)。
-- 弱点表 (role/Sorcerer の weak_magic_table) の魔法名は 'エン' を付ければエン系名になる
local ENSPELL_BY_ELEMENT = {
    [0] = { name = 'エンファイア', sids = { 94, 277 } },
    [1] = { name = 'エンブリザド', sids = { 95, 278 } },
    [2] = { name = 'エンエアロ',   sids = { 96, 279 } },
    [3] = { name = 'エンストーン', sids = { 97, 280 } },
    [4] = { name = 'エンサンダー', sids = { 98, 281 } },
    [5] = { name = 'エンウォータ', sids = { 99, 282 } },
}
local ENSPELL_DEFAULT_ELEMENT = 4  -- 弱点も天気の属性も無い時
local ENSPELL_REMAIN_MIN = 60  -- 残りがこれ未満ならかけ直す
local ENSPELL_PENDING_MAX = 10 -- これだけ待って着弾しなければ中断とみなす
local ENSPELL_ENEMY_RANGE = 50 -- 戦闘外はこの距離に敵が居る時だけ唱える (BRD の歌と同じ)

-- 着弾待ち。{ at = 唱えた時刻, element = 唱えた属性, remain = 唱えた時のその属性の残り秒 }
local enspell_pending = nil
-- 着弾のチャット (「→Xは、エンサンダーの効果。」) を待つ listener の id
local enspell_listener = nil

-- 着弾した (または諦めた)。待ちを外して攻撃用の装備に戻す。
-- 戻すのは、着弾のチャットを受けた時にすぐ呼ぶ。0x063 のバフ更新を
-- tick (1 秒おき) で見て戻すと、遅れて敵を倒すのが遅くなる
local function enspell_done()
    if enspell_listener ~= nil then
	incoming_text.remove_listener(enspell_listener)
	enspell_listener = nil
    end
    if enspell_pending ~= nil then
	enspell_pending = nil
	ac_equip.equip_item_by_priority_tree(M.attack_equip)
    end
end

-- element のエン系の一番長い残り秒。かかっていなければ 0、分からなければ nil
local function enspell_remain(element)
    if ac_buff.self_updated_at == nil then
	return nil
    end
    local max = 0
    for _, sid in ipairs(ENSPELL_BY_ELEMENT[element].sids) do
	for _, r in ipairs(ac_buff.self_remains(sid) or {}) do
	    if r > max then
		max = r
	    end
	end
    end
    return max
end

-- 今かかっているエン系の属性と残り秒。かかっていなければ nil, 0
local function enspell_current()
    local element, max = nil, 0
    for e in pairs(ENSPELL_BY_ELEMENT) do
	local r = enspell_remain(e) or 0
	if r > max then
	    element, max = e, r
	end
    end
    return element, max
end

-- ターゲットの弱点の属性。分からなければ nil
local function enspell_weak_element()
    local mob = windower.ffxi.get_mob_by_target("t")
    local weak = mob ~= nil and role_Sorcerer.weak_magic_table[mob.name] or nil
    if weak == nil then
	return nil
    end
    for e, ensp in pairs(ENSPELL_BY_ELEMENT) do
	if ensp.name == 'エン'..weak[1] then
	    return e
	end
    end
    return nil
end

-- 唱える属性。弱点 > 天気 > 既定
local function enspell_element()
    local e = enspell_weak_element()
    if e ~= nil then
	return e
    end
    local info = windower.ffxi.get_info()
    local weather = info ~= nil and res.weather[info.weather] or nil
    if weather ~= nil and ENSPELL_BY_ELEMENT[weather.element] ~= nil then
	return weather.element
    end
    return ENSPELL_DEFAULT_ELEMENT
end

-- task がコマンドを送る時に呼ばれる。属性はここで決める (積んだ後で
-- ターゲットが替わる事があるので)。唱えてから着替える。
-- 強化スキルは詠唱完了時に効くので、詠唱中に着け終われば間に合う。
-- main/sub も替えるので TP は消える
local function enspell_sent()
    local element = enspell_element()
    command.send('input /ma '..ENSPELL_BY_ELEMENT[element].name..' <me>')
    enspell_pending = { at = os.time(), element = element,
			remain = enspell_remain(element) or 0 }
    if enspell_listener ~= nil then
	incoming_text.remove_listener(enspell_listener)
    end
    local me = windower.ffxi.get_player()
    local my_name = me ~= nil and me.name or nil
    enspell_listener = incoming_text.add_listener(
	ENSPELL_BY_ELEMENT[element].name..'の効果', function(text)
	    -- 他の人にかかった時は戻さない
	    if my_name ~= nil and string.find(text, my_name, 1, true) then
		enspell_done()
	    end
    end)
    ac_equip.equip_item_by_priority_tree(M.enhance_equip)
end

task.add_command_handler(ENSPELL_COMMAND, enspell_sent)

local function enspell_tick(player)
    if enspell_pending ~= nil then
	local remain = enspell_remain(enspell_pending.element)
	local landed = remain ~= nil and remain > enspell_pending.remain
	if landed or os.time() - enspell_pending.at >= ENSPELL_PENDING_MAX then
	    enspell_done()  -- チャットを取り逃した時の保険
	end
	return
    end
    -- command, delay, duration, period, eachfight
    local t = task.new_task(ENSPELL_COMMAND, 0, 4, 10, false)
    if (player.status ~= pstatus.IDLE and player.status ~= pstatus.ENGAGED) or
	not acmob.enemy_near(player, ENSPELL_ENEMY_RANGE) or ac_buff.self_updated_at == nil then
	task.remove_task(task.PRIORITY_LOW, t)
	return
    end
    -- 切れかけ、または弱点が分かっていて今の属性と違う時に唱える。
    -- 天気で選んだ属性は、天気が変わる度に唱え直さないよう切り替えの理由にしない
    local current, remain = enspell_current()
    local weak = enspell_weak_element()
    if remain < ENSPELL_REMAIN_MIN or (weak ~= nil and weak ~= current) then
	task.set_task(task.PRIORITY_LOW, t)
    end
end

function M.invoke_magick_buff(player, magic, onoff, duration, need_mp)
    -- 間隔90固定なのどうにしかする
    M.invoke_magick_debuff(player, magic, onoff, duration, need_mp)
end
function M.invoke_magick_debuff(player, magic, onoff, duration, need_mp)
    if player.vitals.mp < need_mp then
	return
    end
    local level = task.PRIORITY_LOW
    local c = 'input /ma '..magic..' <t>'
    -- command, delay, duration, period, eachfight
    local t = task.new_task(c, 2, duration, 90, true)
    if onoff then
	task.set_task(level, t)
    else
	task.remove_task(level, t)
    end
end

function M.main_tick(player)
    convert_tick(player)
    enspell_tick(player)
    if role_Melee.main_tick ~= nil then
	role_Melee.main_tick(player)
    end
    if role_Sorcerer.main_tick ~= nil then
	role_Sorcerer.main_tick(player)
    end
    if role_Healer.main_tick ~= nil then
	role_Healer.main_tick(player)
    end
    if player.status == pstatus.ENGAGED then -- 戦闘中
	M.invoke_magick_debuff(player, 'ディアIII', true, 5, 45)
	-- M.invoke_magick_debuff(player, 'ディストラII', true, 5, 58)
	-- M.invoke_magick_debuff(player, 'フラズルII', true, 5, 64)
	M.invoke_magick_debuff(player, 'ディストラIII', true, 5, 84)
	M.invoke_magick_debuff(player, 'フラズルIII', true, 5, 90)
    else
	M.invoke_magick_debuff(player, 'ディアIII', false, 5, 45)
	-- M.invoke_magick_debuff(player, 'ディストラII', false, 5, 58)
	-- M.invoke_magick_debuff(player, 'フラズルII', false, 5, 64)
	M.invoke_magick_debuff(player, 'ディストラIII', false, 5, 84)
	M.invoke_magick_debuff(player, 'フラズルIII', false, 5, 90)
    end
    -- MP を使うジョブにリフレシュIII。<pN> は PT の並びから決める。
    -- 以前は member_table の target を見ていたが、どこでも設定されて
    -- おらず (呼ばれない関数の中だけで入れていた)、一度も唱えていなかった
    local party = windower.ffxi.get_party()
    for i = 1, 5 do
	local member = party["p"..i]
	local info = member ~= nil and member.id ~= nil and
	    ac_party.member_table[member.id] or nil
	if info ~= nil and member.mob ~= nil and
	    utils.table.contains({"BLM", "WHM", "PLD", "RUN", "GEO"}, info.main_job) then
	    local c = 'input /ma リフレシュIII <p'..i..'>'
	    -- command, delay, duration, period, eachfight
	    local t = task.new_task(c, 1, 5, 120, false)
	    task.set_task(task.PRIORITY_LOW, t)
	end
    end
end

function M.sub_tick(player)
    -- コンバートは自分の MP 回復なので、本職 RDM の有無に関係なく撃つ
    convert_tick(player)
    if role_Healer.sub_tick ~= nil then
	role_Healer.sub_tick(player)
    end
    if ac_party.count_member( { main_job="RDM" } ) >= 1 or
	ac_party.count_member() == 1 then -- ソロの時も無し
	return  -- 本職に任せる
    end
    if player.status == pstatus.ENGAGED then -- 戦闘中
	M.invoke_magick_debuff(player, 'ディアII', true, 5, 30)
	M.invoke_magick_debuff(player, 'ディストラ', true, 7, 32)
	M.invoke_magick_debuff(player, 'フラズル', true, 7, 38)
    else
	M.invoke_magick_debuff(player, 'ディアII', false, 5, 30)
	M.invoke_magick_debuff(player, 'ディストラ', false, 7, 32)
	M.invoke_magick_debuff(player, 'フラズル', false, 7, 38)
    end
end

M.attack_equip = {
    main = {
	21627, -- クロセアモース
	21621, -- ネイグリング
    },
    sub = {
	21565, -- トーレット
	21621, -- ネイグリング
    },
    head = {
	23402, -- ＶＩシャポー+3
	23732, -- マリグナスシャポー
	26721, -- ラビッドバイザー
    },
    body = {
	23156, -- ＬＴサヨン+2 - 命54攻54魔命54魔攻49 被ダメ-13#
	23469, -- ＶＩタバード+3
	23733, -- マリグナスタバード
    },
    hands = {
	23734, -- マリグナスグローブ
    },
    legs = {
	23290, -- ＬＴフュゾー+2
	23735, -- マリグナスタイツ
	23725, -- ヴォルトホーズ
    },
    feet = {
	23357, -- ＬＴウゾー+2
	23736, -- マリグナスブーツ
    },
    neck = {
	26004, -- リソムネックレス
    },
    waist = {
	28428, -- セールフィベルト+1
	26361, -- ゲルドルベルト+1
	26360, -- ゲルドルベルト
    },
    left_ear = {
	26084, -- シェリダピアス
    },
    right_ear = {
	25446, -- レサジーピアス+2
	25445, -- レサジーピアス+1
	25444, -- レサジーピアス
    },
    left_ring = {
	26229,  -- レコリング
	26189,  -- 月明の指輪
	26182,  -- シーリチリング+1
	26212,  -- ムンムリング
    },
    right_ring = {
	15543,  -- ラジャスリング
	26173,  -- アペートリング
	26182,  -- シーリチリング+1
	26181,  -- シーリチリング
    },
    back = {
	-- 26250, -- スセロスケープ (攻+20、命+20) 狙って装備できないので一旦なし
    },
}

M.enhance_equip = { -- 強化スキル装備 (主にエン系用)
    main = {
	20614, -- プクラトムージュ+1
	20613, -- プクラトムージュ
    },
    sub = {
	26419, -- アムラピシールド
    },
    ammo = {
    },
    head = {
	26790, -- ビファウルクラウン(強化スキル+16)
    },
    body = {
	23469, -- ＶＩタバード+3 (強化スキル+23)
    },
    hands = {
	23536, -- ＶＩグローブ+3 (強化スキル+24)
    },
    legs = {
	23580, -- ＡＴタイツ+3 (強化スキル+21)
    },
    feet = {
	23357, -- ＬＴウゾー+2 (強化スキル+30)
    },
    neck = {
	26016, -- インカンタートルク (魔法+10)
    },
    waist = {
	10821, -- オリンポスサッシュ (強化+5)
    },
    left_ear = {
	26095, -- ミミルピアス (強化+10)
    },
    right_ear = {
	28506, -- アンドアーピアス (強化+5)
    },
    left_ring = {
	26184, -- スティキニリング+1 (魔法+8)
	26183, -- スティキニリング (魔法+5)
    },
    right_ring = {
	26184, -- スティキニリング+1 (魔法+8)
	26183, -- スティキニリング  (魔法+5)
    },
    back = {
	-- 27610, --フィフォレケープ+1 (強化+9)
	-- 28621, -- ゴストファイケープ
    },
    
}

M.chaos_equip = {
    main = {
	21646, -- カリブルヌス D181
	21645, -- カリブルヌス D172
	21644, -- カリブルヌス D165
	21643, -- カリブルヌス D156
    },
}

M.fc_equip = {
    left_ring = {
	26229, -- レコリング
    }
}

-- 未使用だった JA・魔法 (アイテムを消費しないもの) を足す。表の並びが優先順
role.append_rows(M.main_job_prob_table, {
    { 50, 60, 'input /ja サボトゥール <me>', 0 },
    { 50, 60, 'input /ja クイックマジック <me>', 0 },
    { 50, 30, 'input /ma スロウII <t>', 3, when = role.when_mp },
    { 50, 30, 'input /ma パライズII <t>', 3, when = role.when_mp },
    { 50, 30, 'input /ma アドルII <t>', 3, when = role.when_mp },
    { 50, 30, 'input /ma ブラインII <t>', 3, when = role.when_mp },
    { 50, 30, 'input /ma グラビデII <t>', 3, when = role.when_mp },
    { 50, 30, 'input /ma イナンデーション <t>', 3, when = role.when_mp },
    { 10, 60, 'input /ma ディスペル <t>', 3, when = role.when_mp },
    { 50, 60, 'input /ma リジェネII <me>', 4 },
    { 50, 60, 'input /ma プロテスV <me>', 5 },
    { 50, 60, 'input /ma シェルV <me>', 5 },
})

return M
