-- 吟遊詩人

local M = {}

local command = require 'command'
local runner = require 'runner'
local contents = require 'contents'
local io_chat = require 'io/chat'
local task = require 'task'
local utils = require 'utils'
local acmob = require 'mob'
local role_Melee = require 'role/Melee'
local pstatus = require 'player_status'
local res_name = require 'res_name'
local ac_buff = require 'ac/buff'
local ac_party = require 'ac/party'
local ac_equip = require 'ac/equip'
local song_plan = require 'job/song_plan'
local control = require 'control'

-- prob の行を、サイコロでなく必要な時に使う (prob.lua の send_command_need)。
-- status の無い行は when で使う条件を書く
M.prob_by_need = true

M.main_job_prob_table = {
    -- { 100, 60, 'input /ma 魔法のフィナーレ <t>', 8, true },
    -- { 200, 120, 'input /ma 修羅のエレジー <t>', 8, true },
    -- 単体に入れたい時は "input /ja ピアニッシモ <me>; wait 2; " を前に付ける
    { 1000, 120, 'input /ma 魔物のレクイエムVII <t>', 8, true },
    -- { 200, 120, 'input /ma 光のスレノディII <t>', 8, true },
}

M.sub_job_prob_table = {
    { 300, 180/2, 'input /ma 無敵の進撃マーチ <me>', 8 },
    { 200, 180/2, 'input /ma 猛者のメヌエットIII <me>', 8 },
    -- { 200, 120, 'input /ma 戦場のエレジー <t>', 8, true },
}

--
-- 強化の歌
--
-- 歌うかどうかは残り時間で決める。周期では歌わない。
-- 判断そのものは job/song_plan.lua (純関数) にあり、ここは実測値を集めて
-- 渡し、決まった1曲を task に積むだけ。

-- 歌う曲。配列の順がそのまま優先順で、上から埋める。
-- 何曲維持するかは song_plan.keep_plan が決める (自分から増やすのは
-- target_songs まで。それを超えて既にかかっている曲は維持する) ので、
-- ここは多めに並べておいてよい
local SONG_PLANS = {
    attack = { "栄光の凱旋マーチ", "猛者のメヌエットV",
	       "怪力のエチュード", "妙技のエチュード",
	       "猛者のメヌエットIV" },
    safety = { "重装騎兵のミンネV", "闘龍士のマンボ", "栄光の凱旋マーチ",
	       "重装騎兵のミンネIV", "戦士達のピーアンVI" },
}

-- 歌唱時間 (res/spells.lua の cast_time = 8) に余裕を足したもの。
-- task はこの間だけ次のコマンドを止める
local SONG_DURATION = 12

-- 同じ曲を続けて積み直さないための最低間隔。歌うかどうかは残り時間で
-- 決めるので、ここを長くする必要はない
local SONG_PERIOD = 12

-- 歌の効果範囲。これより離れたメンバーには入らないので、欠けていても見ない
local SONG_RANGE = 10

-- パーティメンバーの歌の欠けを、歌い直しの判断に使うか。
-- 0x076 の復号 (ビットの並び順) は実機で検証していない。間違っていると
-- 「常に欠けている」と読めてしまい、今より歌い過ぎる方に倒れる。
-- ac show song all でメンバーの本数が実際と合う事を確かめてから true にする
local USE_MEMBER_LACK = false

-- コマンドを送ってから着弾を待つ上限。歌が中断されると残りが増えないので、
-- いつまでも待たない。歌唱時間 (8秒) に 0x063 が届くまでの余裕を足したもの
local PENDING_MAX = 30
-- 積んでからコマンドが出るまでの上限。task のキューが詰まっている時に、
-- 出ない歌を待ち続けて他の曲まで切らさない為
local QUEUE_MAX = 60

-- クラリオンコール (res/job_abilities.lua [332])。歌える本数が1曲増える。
-- 効果 180 秒。リキャストは recast_id で引く
local CLARION_CALL_ID = 332
local CLARION_CALL_RECAST_ID = 254
local CLARION_CALL_STATUS = 499
local CLARION_CALL_COMMAND = "input /ja クラリオンコール <me>"
-- 送ってから効果が乗るまでの間に積み直さない為の間隔。実際のリキャストは
-- get_ability_recasts で見るので、ここは二重送信を防げるだけでよい
local CLARION_CALL_PERIOD = 30

-- task が実行する時に呼ばれるコマンド。実体は song_sent
local SONG_COMMAND = "//brdsong "

-- 自分が歌った時刻。歌名 => 時刻。
-- 記録するのは「着弾を確認した瞬間」。コマンドを送った時点で記録すると、
-- 中断された歌 (移動中・沈黙・戦闘不能) まで歌った事になる。
-- status を共有する曲は、この時刻の新しい順と実測の長い順を突き合わせて
-- 対応を決めているので、乗っていない歌を「一番新しく歌った」と記録すると
-- 対応が入れ替わり、まだ残りのある曲を歌い直して、本当に切れかけの曲を
-- そのまま切らす (4曲が3曲に減る)。
-- 着弾で記録する限り、時刻の新しい順と残りの長い順は必ず一致する
local my_song = {}

-- 積んだけれど、まだ着弾を確認していない歌。
--   name  : 歌名
--   sid   : status id
--   count : コマンドを送った時の、その status の本数
--   min   : コマンドを送った時の、その status の一番短い残り
--   at    : コマンドを送った時刻 (まだ送っていなければ積んだ時刻)
--   sent  : コマンドを送ったか
--   inst  : その歌の為に選んだ楽器 (item id)。着弾するまで着けておく為
-- 着弾するまで次を積まない。判定できないまま次を積むと、まだ残り 0 に
-- 見えている曲をもう一度積んだり、対応がずれたまま別の曲を選んだりする。
--
-- 「0x063 が来たか」では判定できない (歌に限らずどのバフが変わっても飛ぶ)。
-- 「その曲の残りが増えたか」でも判定できない (status を共有する曲は、歌った
-- 瞬間に対応が入れ替わって別の曲の残りを拾う)。
-- そこで、その status の実測そのものを見る。歌が乗れば、本数が増えるか、
-- 一番短い残りが伸びるかのどちらかが必ず起きる。
-- 見るのは「コマンドを送った時」の値。積んだ時の値と比べると、キューで
-- 待っている間に同じ status の曲が切れただけで「着弾した」と読んでしまう
local pending = nil
-- ダウルダヴラで枠を増やした曲。効果が低いので、着弾後すぐ普段の楽器で
-- 同じ曲を歌い直して上書きする (歌い直しは枠を増やさない)
local redo_song = nil

-- 歌名(ja) => status id。res.spells の type == "BardSong" から作る。
-- job/COR.lua の get_roll_id_by_name と同じ作り。
-- status を共有する曲があるので、ID から曲名は引けない (逆向きは作らない)。
-- 歌の status の集合 (何本かかっているかを数える為) も同じ所で作る
local song_status_by_name = nil
local song_status_set = nil
local function build_song_status()
    if song_status_by_name ~= nil then
	return
    end
    local res = require('resources')
    song_status_by_name = {}
    song_status_set = {}
    for _, spell in pairs(res.spells) do
	if spell.type == "BardSong" and type(spell.ja) == "string" then
	    song_status_by_name[spell.ja] = spell.status
	    if type(spell.status) == "number" and spell.status > 0 then
		song_status_set[spell.status] = true
	    end
	end
    end
end

local function get_song_status_by_name()
    build_song_status()
    return song_status_by_name
end

-- 自分にかかっている歌の本数。0x063 をまだ受けていなければ nil。
-- 他の詩人 (トラスト含む) の歌も 0x063 には並ぶので、これは「自分の枠が
-- 何本埋まっているか」ではない。歌う判断には使わず (そちらは filled_slots)、
-- ac show song で「誰かが同じ歌を載せていないか」を見る為だけに使う
local function song_count()
    if ac_buff.self_updated_at == nil then
	return nil
    end
    build_song_status()
    local n = 0
    for sid in pairs(song_status_set) do
	n = n + (ac_buff.self_count(sid) or 0)
    end
    return n
end

-- 今装備している楽器の item id。range スロットが空なら nil。
-- 歌える本数は歌い終わった瞬間の楽器で決まるので、判断のたびに見る。
-- 名前ではなく id を返す。ダウルダヴラとラックナシェードは同じ名前で
-- 歌数が違うものがあり、名前では区別できない
local function equipped_instrument_id()
    local items = windower.ffxi.get_items()
    local equipment = items ~= nil and items.equipment or nil
    if equipment == nil or equipment.range == nil or equipment.range <= 0 then
	return nil  -- 楽器を持っていない (短剣で殴っている時など)
    end
    local bag_items = windower.ffxi.get_items(equipment.range_bag)
    local item = bag_items ~= nil and bag_items[equipment.range] or nil
    if item == nil or item.id == nil then
	return nil
    end
    return item.id
end

local function has_clarion_call(player)
    for _, id in ipairs(player.buffs or {}) do
	if id == CLARION_CALL_STATUS then
	    return true
	end
    end
    return false
end

--
-- 楽器の持ち替え
--
-- 歌い始めた直後 (song_sent) に着ける楽器を決める。判断は
-- song_plan.choose_instrument にある。
--   ダウルダヴラ (歌数+2) を持っていて、クラリオンコール中に4曲 / 無しで
--   3曲かかっている時に新しい曲を歌うなら、ダウルダヴラで歌って枠を増やす。
--   それ以外はミラクルチアー。無ければ歌数+1の楽器で持っている物。
-- 枠が増えるのは「今かかっていない曲」を歌った時だけで、歌い直しでは
-- 増えも減りもしない。一度落とした枠はダウルダヴラで歌い直すまで戻らない

-- 普段の楽器。先にある物ほど優先する。歌数+1の物 (song_plan の
-- EXTRA_SONGS_BY_ID が 1 の物)。ミラクルチアーが無ければ持っている物を使う
local KEEP_IDS = {
    22249,         -- ミラクルチアー
    18576, 18575,  -- ダウルダヴラ (Lv95, Lv90)
    21401, 21400,  -- ブラーハープ+1, ブラーハープ
    21407,         -- テルパンダー
    22306,         -- ラックナシェード
}
-- ダウルダヴラ。歌数+2 の Lv99 だけを見る。歌数+1 の物は普段の楽器と
-- 同じ本数までしか載らないので、持ち替える意味がない
local DAURDABLA_IDS = { 18839, 18571 }

-- ids のうち持っている最初の item id。持っていなければ nil。
-- 維持したい本数がこれで決まる。毎 tick 全バッグを走査するのは重いので
-- 覚えておき、装備を入れ替えた時に追随できるよう時々引き直す
local OWNED_RECHECK = 300
local owned_cache = {}  -- ids => { id = 持っている id か false, at = 引いた時刻 }
local function owned_instrument_id(ids)
    local now = os.time()
    local c = owned_cache[ids]
    if c == nil or now - c.at >= OWNED_RECHECK then
	c = { id = false, at = now }
	for _, id in ipairs(ids) do
	    if ac_equip.search_equip_item(id) ~= nil then
		c.id = id
		break
	    end
	end
	owned_cache[ids] = c
    end
    return c.id or nil
end

-- ダウルダヴラ (歌数+2) が装備できる鞄に見つからない時に、どこにあるかを出す。
-- 持っているのに枠が増えない時の切り分け用 (装備できる鞄は inventory と
-- wardrobe 系だけ。モグサッチェルなどにあると、持っていても見つからない)。
-- 毎 tick 全バッグを走査しないよう、owned の引き直しと同じ間隔で 1 回だけ出す
local daurdabla_warned_at = nil
local function warn_daurdabla_missing()
    if not control.debug then
	return  -- 持っていない人のログを埋めない
    end
    local now = os.time()
    if daurdabla_warned_at ~= nil and now - daurdabla_warned_at < OWNED_RECHECK then
	return
    end
    daurdabla_warned_at = now
    local want = {}
    for _, id in ipairs(DAURDABLA_IDS) do want[id] = true end
    local found = {}
    for bname, bag in pairs(windower.ffxi.get_items() or {}) do
	if type(bag) == "table" then
	    for _, e in ipairs(bag) do
		if type(e) == "table" and want[e.id] then
		    table.insert(found, string.format("%s(%d) が %s[%d]",
						       res_name.item_ja(e.id), e.id,
						       tostring(bname), e.slot or -1))
		end
	    end
	end
    end
    io_chat.warnf("ダウルダヴラ (歌数+2) が装備できる鞄に見つからない: %s",
		  #found > 0 and table.concat(found, ", ") or "どの鞄にも無い")
end

-- 今の楽器まわりの状況。get_items を何度も引かないよう、1 tick に1回作る。
---  held : 今かかっている歌の本数。target はこれを下回らない
-- 戻り値:
--   id       : 今着けている楽器の item id (楽器を持っていなければ nil)
--   clarion  : クラリオンコール中か
--   keep_id  : 普段着ける楽器の item id。持っていなければ nil
--   grow_id  : 枠を増やす時だけ着ける楽器の item id (ダウルダヴラ)。無ければ nil
--   keep_cap : 普段の楽器で載る本数。クラリオンコール中は1曲多い
--   target   : 維持したい歌の本数
--
-- target を今着けている楽器で決めないのは、ダウルダヴラに持ち替えている間
-- だけ本数が増えると、普段の楽器に戻した時に一番下の曲が plan から
-- 外れて、誰も残り時間を見ないまま切れる為。持ち替え先も込みで決めておけば
-- 持ち替えても target は動かない
local function instrument_state(player, held)
    local id = equipped_instrument_id()
    local clarion = has_clarion_call(player)
    local keep = owned_instrument_id(KEEP_IDS)
    local grow = owned_instrument_id(DAURDABLA_IDS)
    if grow == nil then
	warn_daurdabla_missing()
    end
    return {
	id = id,
	clarion = clarion,
	keep_id = keep,
	grow_id = grow,
	keep_cap = song_plan.max_songs(keep, clarion),
	target = song_plan.target_songs(keep, grow, clarion, held),
    }
end

-- クラリオンコールを今使えるか。
-- 覚えていない時も get_ability_recasts は 0 (使える) を返し得るので、
-- 習得済みかどうかも確かめる
local function clarion_ready()
    local abilities = windower.ffxi.get_abilities()
    if abilities == nil or abilities.job_abilities == nil then
	return false
    end
    if not utils.table.contains(abilities.job_abilities, CLARION_CALL_ID) then
	return false
    end
    local recasts = windower.ffxi.get_ability_recasts()
    local recast = recasts ~= nil and recasts[CLARION_CALL_RECAST_ID] or nil
    return recast ~= nil and recast <= 0
end

-- クラリオンコールを使う。使えば1曲増やせて、リキャストが明けている時だけ。
-- 歌より先に出したいので PRIORITY_HIGH に積む。
-- 効果は 180 秒あるので、ここから歌い始めても枠を増やし切る時間はある
--- filled : 今かかっている歌の本数
local function clarion_tick(inst, filled)
    if inst.clarion then
	return  -- もうかかっている
    end
    if not song_plan.want_clarion_call(filled, inst.keep_id, inst.grow_id) then
	return  -- 使っても増やせない
    end
    if not clarion_ready() then
	return
    end
    -- command, delay, duration, period, eachfight
    task.set_task(task.PRIORITY_HIGH,
		  task.new_task(CLARION_CALL_COMMAND, 0, 2,
				CLARION_CALL_PERIOD, false))
end

-- 今の状況で歌う曲の並び (優先順の全曲)。何曲維持するかは
-- song_plan.keep_plan が決めるので、ここでは切り詰めない。
-- need_safety() は今のターゲットで決まるので、戦闘の切れ目で裏返る。
-- 構成が入れ替わると新しい方の曲が全部「未掛かり」に見えて全曲歌い直しに
-- なるので、一定時間続いた時だけ切り替える
local PLAN_SWITCH_SEC = 10
local plan_key = "attack"
local plan_pending = nil
local plan_pending_at = 0

local function current_plan()
    local want = M.parent.need_safety() and "safety" or "attack"
    local now = os.time()
    if want == plan_key then
	plan_pending = nil
    elseif plan_pending ~= want then
	plan_pending = want
	plan_pending_at = now
    elseif now - plan_pending_at >= PLAN_SWITCH_SEC then
	plan_key = want
	plan_pending = nil
    end
    return SONG_PLANS[plan_key]
end

-- plan を status id ごとの本数に畳む
local function plan_status_count(plan, status_of)
    local need = {}
    for _, name in ipairs(plan) do
	local sid = status_of[name]
	if sid ~= nil then
	    need[sid] = (need[sid] or 0) + 1
	end
    end
    return need
end

-- 歌の範囲内にいるパーティメンバーで、本数が足りていない family を返す。
-- メンバー側は 0x076 の有無しか取れないので、見られるのは本数だけ。
-- 歌えば範囲内の全員に入るので、対象を変える必要はない
local function lacking_status(plan, status_of)
    local lacking = {}
    local me = windower.ffxi.get_mob_by_target("me")
    if not USE_MEMBER_LACK or me == nil or me.x == nil then
	return lacking
    end
    local need = plan_status_count(plan, status_of)
    local party = windower.ffxi.get_party()
    for i = 1, 5 do
	local member = party["p"..i]
	local mob = member ~= nil and member.mob or nil
	if mob ~= nil and mob.x ~= nil then
	    local dx = mob.x - me.x
	    local dy = mob.y - me.y
	    if math.sqrt(dx*dx + dy*dy) <= SONG_RANGE then
		for sid, n in pairs(need) do
		    local c = ac_party.member_buff_count(mob.id, sid)
		    if c ~= nil and c < n then
			lacking[sid] = true
		    end
		end
	    end
	end
    end
    return lacking
end

-- 直近で plan を一巡して歌ったのに、まだ枠が埋まっていないか。
-- plan は song_plan.keep_plan が維持できる本数まで絞ってあるので、埋まらない
-- のは song_plan.EXTRA_SONGS_BY_ID の見積もりが実機とずれている時。
-- 放っておくと新しい歌が古い歌を押し出して永久に歌い続ける
local WARN_INTERVAL = 300
local warned_at = 0
local function warn_overflow(plan, remains)
    local now = os.time()
    local window = #plan * SONG_DURATION * 2
    for _, name in ipairs(plan) do
	local at = my_song[name]
	if at == nil or now - at > window then
	    return  -- 直近で全曲を歌ってはいないので、判断できない
	end
    end
    for _, r in ipairs(remains) do
	if r <= 0 then
	    if now - warned_at > WARN_INTERVAL then
		warned_at = now
		io_chat.warnf("歌が %d 曲は維持できていません。"..
			      "song_plan.EXTRA_SONGS_BY_ID を見直してください",
			      #plan)
	    end
	    return
	end
    end
end

-- plan の各曲の残り秒を出す。表示コマンドと共用する
local function plan_remains(plan)
    local status_of = get_song_status_by_name()
    local remains_of = {}
    for _, name in ipairs(plan) do
	local sid = status_of[name]
	if sid ~= nil and remains_of[sid] == nil then
	    remains_of[sid] = ac_buff.self_remains(sid)
	end
    end
    return song_plan.plan_remains(plan, status_of, remains_of, my_song,
				  lacking_status(plan, status_of))
end

-- 自分が押さえている歌の枠の数。渡した曲のうち、今かかっているものを数える。
-- ac_buff には他の詩人 (トラスト含む) の歌も並ぶので、そちらを数えると枠が
-- 埋まって見えて、ダウルダヴラに持ち替えられず4曲目を足せなくなる。
-- 歌の枠は詩人ごとに別なので、数えるのは自分の歌う曲 (SONG_PLANS) だけでよい
local function filled_slots(remains)
    local n = 0
    for _, r in ipairs(remains) do
	if r > 0 then
	    n = n + 1
	end
    end
    return n
end

-- 今の楽器まわりと、維持する曲・その残り秒。song_tick と表示で共用する。
-- 優先順の全曲で残りを出してから切り詰める。先に切り詰めると、優先順の
-- 下にある「今かかっている曲」が消えて、誰も歌い直さないまま切れる。
-- 維持したい本数が今かかっている本数を下回らないので、楽器の状況は
-- 全曲の残りを出した後でないと作れない
--
-- 枠の数は今の plan ではなく、全 plan の曲で数える。attack と safety が
-- 入れ替わった直後は前の plan の曲が枠を埋めているのに、今の plan だけ
-- 数えると空きに見え、ダウルダヴラに持ち替えて枠を増やしに行ってしまう。
-- USE_MEMBER_LACK の間は、範囲内のメンバーに欠けている曲もここで空きに数える
-- (plan_remains が 0 にする) ので、全員に載り切るまで枠を増やしに行く。
-- 戻り値: 楽器まわり, 維持する曲, その残り秒, 押さえている枠の数
local ALL_SONGS = {}
do
    local seen = {}
    for _, plan in ipairs({ SONG_PLANS.attack, SONG_PLANS.safety }) do
	for _, name in ipairs(plan) do
	    if not seen[name] then
		seen[name] = true
		table.insert(ALL_SONGS, name)
	    end
	end
    end
end

local function song_state(player)
    local full = current_plan()
    local full_remains = plan_remains(full)
    local filled = filled_slots(plan_remains(ALL_SONGS))
    local inst = instrument_state(player, filled)
    local plan, remains = song_plan.keep_plan(full, full_remains, inst.target)
    return inst, plan, remains, filled
end

-- status_id の実測の、本数と一番短い残り。self_remains は降順なので末尾が最短
local function family_state(sid)
    local rs = sid ~= nil and ac_buff.self_remains(sid) or nil
    if rs == nil then
	return 0, 0
    end
    return #rs, rs[#rs] or 0
end

-- 歌い始めた直後に、歌い終わる時に着けておきたい楽器を決める。
-- 歌える本数は歌い終わった瞬間の楽器で決まるので、詠唱中に着け終われば
-- 間に合う。決めた楽器は pending.inst に残し、着弾待ちの間に着いて
-- いなければ着け直す (instrument_tick)。
-- 歌い終わった後は戻さない。次の歌を歌い始める時にまた選ぶ
local function start_instrument(song_name)
    local player = windower.ffxi.get_player()
    if player == nil then
	return nil
    end
    local held = filled_slots(plan_remains(ALL_SONGS))
    local remains = plan_remains({ song_name })
    local new_song = (remains[1] or 0) <= 0
    local clarion = has_clarion_call(player)
    local grow = owned_instrument_id(DAURDABLA_IDS)
    local keep = owned_instrument_id(KEEP_IDS)
    local id = song_plan.choose_instrument(held, clarion, new_song, grow, keep)
    if control.debug then
	io_chat.printf("楽器: %s 歌 %d曲 クラリオン %s 新しい曲 %s → %s (今 %s)",
		       song_name, held, tostring(clarion), tostring(new_song),
		       id ~= nil and res_name.item_ja(id) or "触らない",
		       tostring(equipped_instrument_id()))
    end
    return id
end

-- 歌っている間、決めた楽器が着いているかを見て、着いていなければ着ける
local function instrument_tick()
    if pending == nil or not pending.sent or pending.inst == nil then
	return
    end
    if equipped_instrument_id() ~= pending.inst then
	io_chat.infof("歌 %s: %s に持ち替え", pending.name,
		      res_name.item_ja(pending.inst))
	ac_equip.equip_item("range", pending.inst)
    end
end

-- task がコマンドを送る時に呼ばれる。ここが「歌い始めた瞬間」なので、
-- 着弾の判定に使う実測はここで取り直す。
-- 歌の装束は送ってから着る。効果は歌い終わった時の装備で決まるので、
-- 詠唱中に着け終われば間に合う (RDM のエン系と同じ)。
-- 戻すのは waiting_song が着弾/中断を判定した時。
-- 積んだ歌と違う曲が出て来る事がある (待っている間に諦めた後で task の
-- キューから出て来た時) ので、送った曲でそのまま作り直す
local function song_sent(song_name)
    local sid = get_song_status_by_name()[song_name]
    if sid == nil then
	pending = nil  -- status が引けない曲は着弾を判定できない。待たない
    else
	local count, min = family_state(sid)
	pending = { name = song_name, sid = sid, count = count, min = min,
		    at = os.time(), sent = true }
    end
    command.send("input /song "..song_name.." <me>")
    if pending ~= nil then
	ac_equip.equip_item_by_priority_tree(M.song_equip)
	-- 歌い始めた直後に楽器を着る。歌い終わる瞬間の楽器で枠が決まる
	pending.inst = start_instrument(song_name)
	instrument_tick()
    end
end

task.add_command_handler(SONG_COMMAND, song_sent)

-- 積んだ歌の着弾待ちか。着弾した/諦めたら pending を畳んで false を返す
local function waiting_song()
    if pending == nil then
	return false
    end
    local now = os.time()
    if not pending.sent then
	if now - pending.at >= QUEUE_MAX then
	    pending = nil  -- キューから出て来ない。積み直す
	    return false
	end
	return true
    end
    local count, min = family_state(pending.sid)
    if count > pending.count or min > pending.min then
	my_song[pending.name] = now  -- 着弾した。歌った時刻はここで記録する
	for _, id in ipairs(DAURDABLA_IDS) do
	    if pending.inst == id and owned_instrument_id(KEEP_IDS) ~= nil then
		redo_song = pending.name
	    end
	end
	pending = nil
	ac_equip.equip_item_by_priority_tree(M.attack_equip)
	return false
    end
    if now - pending.at >= PENDING_MAX then
	-- 中断されたらしい。歌った事にはしないので、この曲は残りの実測どおり
	-- 「切れかけ」のまま見え、次の tick で歌い直される
	pending = nil
	ac_equip.equip_item_by_priority_tree(M.attack_equip)
	return false
    end
    return true
end

-- 周囲に敵がいるか。街中で歌い続けない為の門番。
--
-- ゾーンでは判断できない。アルザビやアトルガン白門は普段は街だが、
-- ビシージ中は敵が湧く。街を除外すると、そこで歌わなくなる。
--
-- acmob.is_mob_attackable は使わない。あちらは「自分が殴れるか」なので、
-- NPC にヘイトが向いている敵を弾く。ビシージの敵はほとんどそれに当たる。
-- ここで見たいのは「敵がそこに居るか」だけ。
--
-- 範囲は視界の広さに合わせる。get_mob_array に載るのはクライアントが
-- 持っている範囲 (50 前後) までなので、ここを大きくすると実質
-- 「クライアントが敵を1体でも知っているか」になる。街ではそれが 0 なので、
-- 街を弾く目的はこれで足りる。狭くするとビシージで門から寄って来る敵に
-- 気付くのが遅れ、4曲揃う前に接敵する
local SONG_ENEMY_RANGE = 50

local function enemy_near(player)
    if player.status == pstatus.ENGAGED then
	return true  -- 戦闘中。相手が索敵の外に居ても敵は居る
    end
    local me = windower.ffxi.get_mob_by_target("me")
    if me == nil or me.x == nil then
	return false
    end
    for _, mob in pairs(windower.ffxi.get_mob_array()) do
	-- is_mob_attackable ではなく is_enemy。前者は claim まで見るので、
	-- NPC にヘイトが向いている敵 (ビシージはほとんどそれ) を弾いてしまう
	if acmob.is_enemy(mob) and mob.x ~= nil and
	    acmob.distance(mob, me) <= SONG_ENEMY_RANGE then
	    return true
	end
    end
    return false
end

-- クラリオンコール中で、まだ自分の歌の枠が最大まで埋まっていないか。
-- song_tick が毎 tick 決める。この間は敵への歌 (レクイエム等) と
-- ピアニッシモで配る歌を出さない。それらで詠唱の時間を使うと、
-- クラリオンコールが切れるまでに枠を増やし切れない (Opaopa 12-18)
local clarion_growing = false

-- 敵に歌う曲 (main_job_prob_table の <t> の歌) が積まれていたら外す
local function remove_enemy_songs()
    for _, p in ipairs(M.main_job_prob_table) do
	local c = p[3]
	if string.find(c, "<t>", 1, true) then
	    -- command, delay, duration, period, eachfight
	    local t = task.new_task(c, 0, 0, 0, false)
	    for _, level in ipairs({ task.PRIORITY_TOP, task.PRIORITY_HIGH,
				     task.PRIORITY_MIDDLE, task.PRIORITY_LOW }) do
		task.remove_task(level, t)
	    end
	end
    end
end

-- クラリオンコールで枠を増やしている最中か。battle/melee が、この間は
-- WS とアビ・魔法 (prob) を積まないために見る
function M.clarion_growing()
    return clarion_growing
end

local function song_tick(player)
    clarion_growing = false
    -- 待機中と戦闘中だけ。死亡/イベント/休憩/マウント中は歌えない
    if player.status ~= pstatus.IDLE and player.status ~= pstatus.ENGAGED then
	return
    end
    -- 0x063 をまだ受けていない間は残り時間が分からない。未掛かり扱いで
    -- 歌い出すと今より無駄になるので、届くまで何もしない
    if ac_buff.self_updated_at == nil then
	return
    end
    -- 積んだ歌が着弾するまで次を積まない。
    -- 残りを出すより先に見る。着弾した時刻の記録がここで入るので、後から
    -- 見ると status を共有する曲の対応が1 tick ずれ、乗ったばかりの曲を
    -- もう一度歌ってしまう
    local waiting = waiting_song()
    local enemy = enemy_near(player)
    local inst, plan, remains, filled = song_state(player)
    clarion_growing = inst.clarion and filled < inst.target
    -- クラリオンコールで増やした枠が、効果が切れた後も残っている。
    -- 枠は効果時間中に歌い直せば減らないが、1曲でも切らすと戻らない。
    -- その間は敵がいなくても、早めに最優先で歌い直す
    local protecting = not inst.clarion and filled > inst.keep_cap
    if clarion_growing then
	remove_enemy_songs()
    end
    -- 歌っている間、決めた楽器が着いているかを見る (効かなかった時の着け直し)
    instrument_tick()
    if waiting then
	return
    end
    -- 周囲に敵がいない間は歌わない。街に立っているだけで歌い続けない為。
    -- 着弾待ちより後に見る。歌い終わる前に敵が居なくなっても、その歌の
    -- 着弾は記録しないと status を共有する曲の対応が狂う
    if not enemy and not protecting then
	return
    end
    -- 枠を増やせるなら歌う前に使う。歌の着弾を待っている間は使わない
    -- (その歌には間に合わず、効果時間だけ減る)
    clarion_tick(inst, filled)
    warn_overflow(plan, remains)
    -- クラリオンコール中で、まだ枠が最大まで埋まっていない。効果が切れると
    -- 増やせなくなるので、枠を増やす歌を他のタスクより先に出す
    local growing = clarion_growing
    -- ダウルダヴラで歌った曲を、普段の楽器で歌い直す。まだ載っている時だけ
    -- (切れていたら通常の経路で歌い直すので二重に歌わない)。
    -- 枠を増やしている間は後回しにする (歌い直しは枠を増やさない)
    local name = nil
    if redo_song ~= nil and not growing then
	if (plan_remains({ redo_song })[1] or 0) > 0 then
	    name = redo_song
	end
	redo_song = nil
    end
    if name == nil then
	if not song_plan.should_sing(remains, protecting) then
	    return
	end
	name = song_plan.pick_song(plan, remains)
	if name == nil then
	    return
	end
    end
    local sid = get_song_status_by_name()[name]
    if sid ~= nil then
	-- 積んだ印。実測は song_sent (コマンドを送る時) で取り直す
	local count, min = family_state(sid)
	pending = { name = name, sid = sid, count = count, min = min,
		    at = os.time(), sent = false }
    end
    -- command, delay, duration, period, eachfight
    if protecting then
	remove_enemy_songs()  -- 枠を守る歌より先に敵への歌を出さない
    end
    task.set_task((growing or protecting) and task.PRIORITY_TOP
		      or task.PRIORITY_MIDDLE,
		  task.new_task(SONG_COMMAND..name, 0, SONG_DURATION,
				SONG_PERIOD, false))
    if growing and control.debug then
	io_chat.printf("歌: クラリオン中 %d/%d 曲なので %s を最優先で歌う",
		       filled, inst.target, name)
    end
    if protecting and control.debug then
	io_chat.printf("歌: 増やした枠 %d/%d 曲を守るので %s を最優先で歌う",
		       filled, inst.keep_cap, name)
    end
end

-- ララバイは強化ではなく敵への睡眠。残り時間の管理とは別枠で、
-- ソーティの戦闘中だけ <t> に歌う (元の song_tick の挙動そのまま)
local function lullaby(song_name, on, delay)
    -- command, delay, duration, period, eachfight
    local t = task.new_task("input /song "..song_name.." <t>", delay, 10, 24, true)
    if on then
	task.set_task(task.PRIORITY_MIDDLE, t)
    else
	task.remove_task(task.PRIORITY_MIDDLE, t)
    end
end

local function lullaby_tick(player)
    local on = contents.match_contents_name("sortie") and
	player.status == pstatus.ENGAGED
    lullaby("魔物達のララバイ", on, 0)
    lullaby("魔物達のララバイII", on, 20)
end

-- MP を多く使うメインジョブのパーティメンバーに、ピアニッシモでバラード II/III と
-- 栄光の凱旋マーチを配る。
-- 戦闘中だけ。範囲の歌より後に回したいので PRIORITY_LOW に積む。
-- 相手には自分の範囲の歌も乗っていて、枠 (楽器の歌数) は共通なので、
-- 配った分だけ範囲の歌が押し出される。
-- 宛先は名前で書く。ac_party.member_table の target は誰も入れていない
-- 赤は近接攻撃もするので、範囲の歌を押し出さないよう普段は入れない。
-- MP が BALLAD_RDM_MPP % 以下の時だけ配る
local BALLAD_JOBS = { "SCH", "SMN", "BLM", "WHM", "GEO" }
local BALLAD_RDM_MPP = 50
local BALLADS = {  -- 歌名, 覚えるレベル (res/spells.lua)
    { "魔道士のバラードIII", 85 },
    { "魔道士のバラードII", 55 },
    { "栄光の凱旋マーチ", 60 },
}
local BALLAD_PERIOD = 120  -- 歌の効果時間 (装備・楽器の延長は見ない)
-- ミラクルチアーを持っている時の間隔。効果時間が長いので 15 分に 1 回
local BALLAD_PERIOD_MIRACLE = 15*60
local MIRACLE_CHEER_IDS = { 22249 }  -- ミラクルチアー (KEEP_IDS の先頭と同じ)
-- 範囲の強化歌を全部かけ終え、どれも残りがこれ (秒) 以上ある時だけ配る。
-- 配っている間に範囲の歌が切れかけないよう、余裕のある時に回す
local BALLAD_SPARE_SEC = 180
-- ピアニッシモ (2秒待ち) + 歌唱 8秒に、ピアニッシモのリキャストが
-- 明けるまでの余裕を足したもの。task はこの間だけ次のコマンドを止める
local BALLAD_DURATION = 16
local PIANISSIMO_STATUS = 409  -- res/buffs.lua

-- task が実行する時に呼ばれるコマンド。引数は "歌名 名前"。実体は ballad_sent
local BALLAD_COMMAND = "//brdballad "

-- 単体で渡す為、ピアニッシモが乗っている時だけ歌う。既に乗っていれば
-- そのまま歌い、乗っていなければ使ってから確かめる。乗らなければ
-- (リキャスト中など) 歌わず、その曲は BALLAD_PERIOD 後に積み直す
local function ballad_sent(arg)
    local song_name, name = string.match(arg, "^(%S+) (%S+)$")
    if song_name == nil then
	return
    end
    local player = windower.ffxi.get_player()
    if player == nil then
	return
    end
    if utils.table.contains(player.buffs or {}, PIANISSIMO_STATUS) then
	command.send("input /song "..song_name.." "..name)
	return
    end
    -- ピアニッシモ → 2 秒待つ → 乗ったか確かめて歌う。tick を止めないよう、
    -- レーンのジョブの中で待つ (以前はここで 2 秒寝て tick ごと止めていた)
    local started = runner.start("brd ballad", function()
	command.send("input /ja ピアニッシモ <me>")
	runner.wait(2)
	local p = windower.ffxi.get_player()
	if p == nil or not utils.table.contains(p.buffs or {}, PIANISSIMO_STATUS) then
	    io_chat.infof("ピアニッシモが乗らないので %s を %s に歌わない",
			  song_name, name)
	    return
	end
	command.send("input /song "..song_name.." "..name)
    -- 優先度は自動移動と同じ MIDDLE。HIGH だと移動中に歌って移動を止める
    end, {priority = runner.PRIORITY_MIDDLE})
    if not started then
	io_chat.infof("%s が実行中なので %s を %s に歌わない",
		      tostring(runner.current()), song_name, name)
    end
end

task.add_command_handler(BALLAD_COMMAND, ballad_sent)

-- 範囲の強化歌がすべて乗っていて、一番短い残りも BALLAD_SPARE_SEC 以上か
local function area_songs_spare(player)
    local _, plan, remains = song_state(player)
    if plan == nil or #plan == 0 then
	return false
    end
    for i = 1, #plan do
	if (remains[i] or 0) < BALLAD_SPARE_SEC then
	    return false
	end
    end
    return true
end

local function ballad_tick(player)
    local party = windower.ffxi.get_party()
    local period = owned_instrument_id(MIRACLE_CHEER_IDS) ~= nil and
	BALLAD_PERIOD_MIRACLE or BALLAD_PERIOD
    local spare = nil  -- 配る相手がいる時だけ調べる
    for i = 1, 5 do  -- ピアニッシモはパーティメンバーにしか使えない
	local member = party["p"..i]
	local info = member ~= nil and member.id ~= nil and
	    ac_party.member_table[member.id] or nil
	local rdm = info ~= nil and info.main_job == "RDM"
	if info ~= nil and type(member.name) == "string" and
	    (rdm or utils.table.contains(BALLAD_JOBS, info.main_job)) then
	    -- 赤は MP が戻ったら、積んであってもまだ歌っていない分を外す
	    -- クラリオンコールで自分の枠を増やしている間は配らない
	    -- 範囲の強化歌に余裕が無い間は配らない (積んであっても外す)
	    if spare == nil then
		spare = area_songs_spare(player)
	    end
	    local on = player.status == pstatus.ENGAGED and
		not clarion_growing and spare and
		(not rdm or (member.mpp or 100) <= BALLAD_RDM_MPP)
	    -- 相手にもう乗っている family は歌わない。0x076 で分かるのは本数
	    -- だけなので、配る曲 (覚えている分) の本数と比べる。バラード II/III
	    -- は同じ family なので 2 本、マーチは範囲の歌と同じ曲なので 1 本。
	    -- 0x076 がまだ届いていない (nil) 時は、これまで通り period で歌う
	    local status_of = get_song_status_by_name()
	    local need = {}
	    for _, b in ipairs(BALLADS) do
		local sid = status_of[b[1]]
		if sid ~= nil and player.main_job_level >= b[2] then
		    need[sid] = (need[sid] or 0) + 1
		end
	    end
	    for _, b in ipairs(BALLADS) do
		local c = BALLAD_COMMAND..b[1].." "..member.name
		-- command, delay, duration, period, eachfight
		local t = task.new_task(c, 0, BALLAD_DURATION, period, false)
		local sid = status_of[b[1]]
		local have = sid ~= nil and
		    ac_party.member_buff_count(member.id, sid) or nil
		local covered = have ~= nil and have >= (need[sid] or 1)
		if on and not covered and player.main_job_level >= b[2] then
		    task.set_task(task.PRIORITY_LOW, t)
		else
		    task.remove_task(task.PRIORITY_LOW, t)
		end
	    end
	end
    end
end

function M.main_tick(player)
    if role_Melee.main_tick ~= nil then
	role_Melee.main_tick(player)
    end
    song_tick(player)
    lullaby_tick(player)
    ballad_tick(player)
end

-- ac show song [all]
-- 判断に使っている値をそのまま出す。USE_MEMBER_LACK を有効にしてよいか、
-- 換算定数がずれていないかを、実機で確かめる為の窓口でもある
function M.show_song(player, arg)
    local inst, plan, remains, filled = song_state(player)
    local status_of = get_song_status_by_name()
    local now = os.time()
    io_chat.set_next_color(5)
    io_chat.print("=== song")
    if ac_buff.self_updated_at == nil then
	io_chat.warn("まだバフの残り時間 (0x063 Order 9) を受け取っていません")
    end
    for i, name in ipairs(plan) do
	local at = my_song[name]
	-- 自分で歌っていない曲は、実測のどれに当たるか決められない
	local remain = remains[i] == song_plan.UNKNOWN and "不明"
	    or (math.floor(remains[i]).."秒")
	io_chat.printf("%d %s status:%s 残り:%s 歌った:%s",
		       i, name, tostring(status_of[name]), remain,
		       at == nil and "-" or (now - at).."秒前")
    end
    io_chat.set_next_color(6)
    io_chat.printf("楽器:%s クラリオンコール:%s 維持したい本数:%d (plan %d曲中%d曲)",
		   inst.id == nil and "なし"
		       or (res_name.item_ja(inst.id).."("..inst.id..")"),
		   tostring(inst.clarion), inst.target,
		   #SONG_PLANS[plan_key], #plan)
    io_chat.printf("押さえている枠:%d 普段の楽器で載る本数:%d 着けたい楽器:%s",
		   filled, inst.keep_cap,
		   inst.target > filled and "ダウルダヴラ込みで増やせる" or "足りている")
    io_chat.printf("クラリオンコール 使いたい:%s 今使える:%s",
		   tostring(song_plan.want_clarion_call(filled, inst.keep_id,
							inst.grow_id)),
		   tostring(clarion_ready()))
    -- 他の詩人 (トラスト含む) の歌も混ざる。判断には使っていない
    io_chat.printf("自分に乗っている歌 (他の詩人の分も含む):%s",
		   tostring(song_count()))
    io_chat.printf("歌う:%s 次の曲:%s メンバー参照:%s 周囲の敵:%s",
		   tostring(song_plan.should_sing(remains)),
		   tostring(song_plan.pick_song(plan, remains)),
		   tostring(USE_MEMBER_LACK),
		   tostring(enemy_near(player)))
    if arg ~= "all" then
	return
    end
    io_chat.set_next_color(5)
    io_chat.print("--- 0x063 自分のバフ")
    for _, b in ipairs(ac_buff.self_all()) do
	io_chat.printf("id:%d raw:%d 残り:%s", b.id, b.raw,
		       b.expiry == nil and "換算できず"
			   or (math.floor(b.expiry - now).."秒"))
    end
    -- 0x076 の復号が合っているかは、ここの本数が実際と合うかで見る
    io_chat.print("--- 0x076 メンバーの歌 (範囲内)")
    for sid, n in pairs(plan_status_count(plan, status_of)) do
	local line = "status:"..sid.." 必要:"..n
	for id, info in pairs(ac_party.member_table) do
	    local c = ac_party.member_buff_count(id, sid)
	    line = line.."  "..tostring(info.name)..":"..tostring(c)
	end
	io_chat.print(line)
    end
end

function M.dothebest_main(player)
    local level = task.PRIORITY_HIGH
    local ja_list = { "クラリオンコール", "ナイチンゲール", "ソウルボイス"}
    for i, ja_name in ipairs(ja_list) do
	local c = "input /ja "..ja_name.." <me>"
	-- command, delay, duration, period, eachfight
	task.set_task(level, task.new_task(c, (i-1)*2, 2, 10, false))
    end
    -- 歌はここでは積まない。普段は song_tick が残り時間で決め、クラリオン
    -- コール中に枠が埋まっていない時だけ最優先で歌う。ここで 7 曲を
    -- period 90 秒で積んでいた時は、dothebest が cont level の戦闘中に毎 tick
    -- 呼ばれるので、残り時間に関係なく 90 秒ごとに歌い直していた (Opaopa 12-21)
end

M.attack_equip = {
    main = {
	21565, -- トーレット
	21585, -- クレパスクラナイフ
    },
    sub = {
	21565, -- トーレット
	21585, -- クレパスクラナイフ
	20604, -- ターニオンダガー+1
	20599, -- カーリ
    },
    head = {
	24270, -- 無の面
	23711, -- ヴォルトティアラ -- 命中+37 飛命+37 ストアTP+6
	23713, -- ヴォルトキャップ -- 全状態異常のレジスト+10
	23429, -- ＦＬキャロ+3
	23094, -- ＦＬキャロ+2
    },
    body = {
	25786, -- アシェーラハーネス
	23496, -- ＦＬオングルリヌ+3
	23161, -- ＦＬオングルリヌ+2
	23715, -- ヴォルトハーネス -- 命中+39 飛命+39 ストアTP+10
	23717, -- ヴォルトジュポン -- 全状態異常のレジスト+10
	26960, -- アノインカラシリス
	26953, -- ヴァニヤローブ -- ヘイスト+3%
    },
    hands = {
	23563, -- ＦＬマンシェト+3
	23228, -- ＦＬマンシェト+2
	23719, -- ヴォルトミトン -- 命中+36 飛命+36 ストアTP+6
	23721, -- ヴォルトブレーサー -- 全状態異常のレジスト+10
	27071, -- ＦＬマンシェト+1
    },
    legs = {
	23723, -- ヴォルトタイツ -- 命中+38 飛命+38 ストアTP+8
	23725, -- ヴォルトホーズ -- 全状態異常のレジスト+10
    },
    feet = {
	23727, -- ヴォルトスパッツ -- 命中+35 飛命+35 ストアTP+6
	23729, -- ヴォルトブーツ -- 全状態異常のレジスト+10
	
    },
    neck = {
	25473, -- バードチャーム+2
	25472, -- バードチャーム+1
	26015, -- コンバタントトルク
	25471, -- バードチャーム
	27507, -- デビアントネクラス (命+5)
    },
    waist = {
	26361, -- ゲルドルベルト+1
	26360, -- ゲルドルベルト
	28440, -- ウィンバフベルト+1
	10828, -- ウィンドバフベルト
    },
    left_ring = {
        26229,  -- レコリング
        26190,  -- 月光の指輪
	26189,  -- 月明の指輪
        26182,  -- シーリチリング+1
        26212,  -- ムンムリング
    },
    right_ring = {
        26173,  -- アペートリング
        15543,  -- ラジャスリング
        26182,  -- シーリチリング+1
	26189,  -- 月明の指輪
        26181,  -- シーリチリング
    },
}

M.fc_equip = {
    left_ring = {
	26229, -- レコリング
    }
}

M.song_equip = {
    sub = {
	20599, -- カーリ
    },
    head = {
	23384, -- ＢＲランドリト+3
	23049, -- ＢＲランドリト+2
	23429, -- ＦＬキャロ+3
	23094, -- ＦＬキャロ+2
	27693, -- ＢＲランドリト+1
    },
    body = {
	23496, -- ＦＬオングルリヌ+3 -- メヌエット+1
	23161, -- ＦＬオングルリヌ+2 -- メヌエット+1
	26917, -- ＦＬオングルリヌ+1 -- メヌエット+1
    },
    hands = {
	23563, -- ＦＬマンシェト+3 -- ヘイスト+1
	23228, -- ＦＬマンシェト+2 -- ヘイスト+1
	27071, -- ＦＬマンシェト+1 -- ヘイスト+1
    },
    legs = {
	23630, -- ＦＬラングラヴ+3 --  バラード+1
	23295, -- ＦＬラングラヴ+2 --  バラード+1
	27256, -- ＦＬラングラヴ+1 --  バラード+1
    },
    feet = {
	23652, -- ＢＲスリッパー+3
	23317, -- ＢＲスリッパー+2
	28253, -- ＢＲスリッパー+1
    },
    neck = {
	26033, -- 月虹の呼び子+1
	26032, -- 月虹の呼び子
	26016, -- インカンタートルク
	26032, -- 月虹の呼び子
    },
    waist = {
	10822, -- ハルフナーサッシュ (弦楽器スキル+5 管楽器スキル+5)
	10826, -- ウィトフルベルト (FC+3%)
    },
    left_ring = {
	26184, -- スティキニリング+1
	26183, -- スティキニリング
    },
    right_ring = {
	26184, -- スティキニリング+1
	26183, -- スティキニリング
    },
}

M.scherzo_equip = {
    feet = {
	23697, -- ＦＬコテュルヌ+3 -- 警戒のスケルツォ+1
	23362, -- ＦＬコテュルヌ+2 -- 警戒のスケルツォ+1
	27430, -- ＦＬコテュルヌ+1 -- 警戒のスケルツォ+1
    },
}

M.chaos_equip = {
    main = {
	21590,-- ンプガンドリング D137
	21589,-- ンプガンドリング D130
	21588,-- ンプガンドリング D124
	21587,-- ンプガンドリング D117
    },
}

return M
