-- エミネンス・レコード (RoE) の目標
--
-- ルーチン的な目標 (デイリー / マンスリー) を、設定されていなければ自動で
-- 設定する (issue #3)。どれを設定するかは ROUTINE で決める (ハードコード)。
-- 目標の設定 (0x10C) と、今の目標 (0x111) / 達成済み (0x112) の読み方は
-- Windower の roe アドオンに倣った。

local M = {}

-- packets は pack も読み込む。data:unpack の b12b20 などの書式はそれで使える
local packets = require 'packets'
local io_chat = require 'io/chat'
local incoming_text = require 'incoming/text'

-- 自動で設定する目標。res/roe_objectives.lua の id。上から順に設定するので、
-- 枠 (MAX_ACTIVE) が埋まったら残りは設定されない。順番が優先順位になる。
-- roe アドオンの data/settings.xml の routine プロファイルから写した (38 個)。
-- HP回復はリーダー別に全員分 (3492〜3702) を入れた。所属ユニティの物だけ送る
M.ROUTINE = {
    3000,  -- ユニティチャットで発言するA(UC)
    3001,  -- ユニティメンバーとパーティを組むA(UC)
    3002,  -- モンスター討伐数合計A(UC)
    3003,  -- アクアン類を倒すA(UC)
    3009,  -- ユニティチャットで発言するB(UC)
    3011,  -- モンスター討伐数合計B(UC)
    3018,  -- ユニティチャットで発言するC(UC)
    3019,  -- ユニティメンバーとパーティを組むC(UC)
    3020,  -- モンスター討伐数合計C(UC)
    3027,  -- ユニティチャットで発言するD(UC)
    3029,  -- モンスター討伐数合計D(UC)
    3031,  -- アクアン類を物理ダメージで倒すD(UC)
    3036,  -- ユニティチャットで発言するE(UC)
    3037,  -- ユニティメンバーとパーティを組むE(UC)
    3038,  -- モンスター討伐数合計E(UC)
    3045,  -- ユニティチャットで発言するF(UC)
    3047,  -- モンスター討伐数合計F(UC)
    3055,  -- ユニティリーダーフェイスと討伐A(UC)
    3056,  -- ユニティリーダーフェイスと討伐B(UC)
    3057,  -- ユニティリーダーフェイスと討伐C(UC)
    3058,  -- ユニティリーダーフェイスと討伐D(UC)
    3059,  -- ユニティリーダーフェイスと討伐E(UC)
    3060,  -- ユニティリーダーフェイスと討伐F(UC)
    3492,  -- HP回復(UC)
    3498,  -- 両手棍ウェポンスキル使用回数(UC)
    3502,  -- HP回復(UC)
    3507,  -- マジックバースト(UC)
    3512,  -- HP回復(UC)
    3522,  -- HP回復(UC)
    3527,  -- マジックバースト(UC)
    3532,  -- HP回復(UC)
    3542,  -- HP回復(UC)
    3547,  -- マジックバースト(UC)
    3548,  -- 片手棍ウェポンスキル使用回数(UC)
    3552,  -- HP回復(UC)
    3562,  -- HP回復(UC)
    3567,  -- マジックバースト(UC)
    3572,  -- HP回復(UC)
    3582,  -- HP回復(UC)
    3587,  -- マジックバースト(UC)
    3592,  -- HP回復(UC)
    3602,  -- HP回復(UC)
    3607,  -- マジックバースト(UC)
    3612,  -- HP回復(UC)
    3622,  -- HP回復(UC)
    3627,  -- マジックバースト(UC)
    3632,  -- HP回復(UC)
    3642,  -- HP回復(UC)
    3647,  -- マジックバースト(UC)
    3652,  -- HP回復(UC)
    3662,  -- HP回復(UC)
    3667,  -- マジックバースト(UC)
    3672,  -- HP回復(UC)
    3682,  -- HP回復(UC)
    3687,  -- マジックバースト(UC)
    3692,  -- HP回復(UC)
    3702,  -- HP回復(UC)
    3707,  -- マジックバースト(UC)
    3779,  -- ゴブリンの不思議箱(M)
    3782,  -- チョコボレース(M)
    4082,  -- モンスター討伐数合計(D)
    4083,  -- 強化をかける(D)
}

-- 自動で設定するか (ac roe on / off)
M.enabled = true

-- 同時に設定できる目標の数
local MAX_ACTIVE = 30
-- 設定を送る間隔 (秒)。1 回に 1 つだけ送る
local ACCEPT_INTERVAL_SEC = 2

-- ユニティの目標は、今受領できるものが限られる:
--   共通 A〜F (res の roe_categories 119〜124): 今週の組のものだけ
--   リーダー別 (125〜133, 136, 137): 自分のユニティリーダーのものだけ
-- 受領できない目標は送らない。どの組・どのリーダーかは roe_categories から引く。
-- 組の番号は 0x110 の Unity (Shared) designator (0=A ... 5=F)、リーダーは
-- 0x061 の Unity ID (1=ピエージェ ... 9=フラヴィリア、11=シルヴィ)。11 は実機で
-- 確かめた (Opachan)。10 をヨランオランとしたのは、カテゴリの並びからの推定
-- (パケット定義には 9 までしか書かれていない)
local SHARED_CATEGORIES = { [119]=0, [120]=1, [121]=2, [122]=3, [123]=4, [124]=5 }
local LEADER_CATEGORIES = {
    [125]=1, [126]=2, [127]=3, [128]=4, [129]=5, [130]=6, [131]=7, [132]=8, [133]=9,
    [136]=10, [137]=11,
}
local char_state = nil       -- 今のキャラの記録 (switch_char)
local switch_char            -- 下で定義する (パケットを読む前に呼ぶ)
local group_of = nil          -- 目標 id => { shared = 組 } か { leader = Unity ID }
local unity_id = nil          -- 自分のユニティリーダー (0x061)。分からなければ nil
local shared_designator = nil -- 今週の共通目標の組 (0x110)。分からなければ nil
local shared_designator_raw = nil  -- 0〜5 以外の値が来た時の値 (ac roe で表示する)
local current_shared         -- 今週の組と、推測したか。下で定義する (active を見る)

local function build_groups()
    group_of = {}
    local res = require 'resources'
    for cid, cat in pairs(res.roe_categories) do
	local g = nil
	if SHARED_CATEGORIES[cid] ~= nil then
	    g = { shared = SHARED_CATEGORIES[cid] }
	elseif LEADER_CATEGORIES[cid] ~= nil then
	    g = { leader = LEADER_CATEGORIES[cid] }
	end
	if g ~= nil then
	    for _, id in ipairs(cat.objectives or {}) do
		group_of[id] = g
	    end
	end
    end
end

-- 今受領できるか。受領できない、または分からない時は false と理由。
-- 通常のクライアントは受領できる目標しか送らないので、分からない時は送らない
-- (受領できない目標の 0x10C をサーバに送らない為)
local function acceptable(id)
    if group_of == nil then
	build_groups()
    end
    local g = group_of[id]
    if g == nil then
	return true
    end
    if g.shared ~= nil then
	local shared = current_shared()
	if shared == nil then
	    return false, "今週の共通の組が分からない"
	elseif g.shared ~= shared then
	    return false, "今週の共通目標ではない"
	end
    end
    if g.leader ~= nil then
	if unity_id == nil then
	    return false, "所属ユニティが分からない"
	elseif g.leader ~= unity_id then
	    return false, "別のユニティの目標"
	end
    end
    return true
end

function M.on_unity_id(id)
    switch_char()
    unity_id = id
    if char_state ~= nil then
	char_state.unity_id = id
    end
end

-- 0〜5 (A〜F) 以外の値は「分からない」とする。そのまま使うと、どの組とも
-- 一致せず共通目標を全部送らなくなる (表示でも string.char が落ちていた)
function M.on_shared_designator(d)
    if type(d) == "number" and d >= 0 and d <= 5 then
	shared_designator = d
    else
	shared_designator = nil
	shared_designator_raw = d
    end
end

local active = nil     -- 今の目標 id => 進捗。0x111 が届くまで nil (分からない)
local complete = {}    -- 達成済みの目標 id => true (0x112)

-- 今日の共通目標の組 (0〜5) と、日付から計算したか。共通目標の組は日ごとに
-- A→B→…→F→A と 1 つずつ進む (6 日周期)。ログで確かめた: 2026-10-01 が D、
-- 10-05〜09 が B〜F、10-12〜16 が C〜F,A、12-08 が F。
-- 0x110 で分からない時は日付から計算する。以前は今入っている共通目標から
-- 推測していたが、受領した目標は週のリセットまで残るので、何日分かの組が
-- 混ざっていて当てにならない
local JST_OFFSET_SEC = 9 * 60 * 60  -- 日本時間
local SHARED_BASE_DAY = 20727  -- 2026-10-01 (日本時間) の 1970-01-01 からの日数
local SHARED_BASE = 3          -- その日の組 (D)
current_shared = function()
    if shared_designator ~= nil then
	return shared_designator, false
    end
    local day = math.floor((os.time() + JST_OFFSET_SEC) / 86400)
    return (SHARED_BASE + day - SHARED_BASE_DAY) % 6, true
end
-- 設定を送った目標 id => 送った時の期間 (period_key)。周期の分からない目標は
-- true。0x112 が届くか、期間が変わるまで送り直さない
local sent = {}
local complete_key = {}  -- 達成済みと分かった時の期間 (ROUTINE の目標だけ)

-- 設定を試みる契機があったか。ログイン (ロード) 時、目標の達成、日付が
-- 変わった時に立て、送る物が無くなったら下ろす。以前はゾーン移動ごとに
-- 届く 0x112 で送った記録を消していたので、受領できない目標をエリアを
-- 越えるたびに送り直して断られていた
local check = true
local check_day = nil  -- 日付 (日本時間) が変わったかを見る

local function want_check()
    check = true
end

--
-- リセットの周期 (すべて日本時間)
--   (D) デイリー: 毎日 0 時
--   (M) マンスリー: 毎月 1 日 0 時
--   (UC) ユニティ: 毎週月曜 0 時
-- 期間が変わったら、送った / 達成済みの記録を消して、もう一度設定してみる。
-- 以前は 0x112 が届くまで (次のゾーン移動まで) 送り直さなかった
--
local cycle_cache = {}

-- 目標のリセットの周期。"D" / "M" / "W" か、分からなければ false
local function cycle_of(id)
    if cycle_cache[id] == nil then
	local res = require 'resources'
	local o = res.roe_objectives[id]
	local en = o ~= nil and o.en or ""
	local c = false
	if en:sub(-3) == "(D)" then
	    c = "D"
	elseif en:sub(-3) == "(M)" then
	    c = "M"
	elseif en:sub(-4) == "(UC)" then
	    c = "W"
	end
	cycle_cache[id] = c
    end
    return cycle_cache[id]
end

-- 今の期間を表す文字列。周期が分からなければ nil
local function period_key(id)
    local c = cycle_of(id)
    local jst = os.time() + JST_OFFSET_SEC
    if c == "D" then
	return os.date("!%Y-%m-%d", jst)
    elseif c == "M" then
	return os.date("!%Y-%m", jst)
    elseif c == "W" then
	-- 1970-01-01 は木曜。+3 して 7 で割ると、月曜始まりの週の番号になる
	return "W"..math.floor((math.floor(jst / 86400) + 3) / 7)
    end
    return nil
end

-- 期間が変わった目標の、送った / 達成済みの記録を消す
-- 送った記録の期間。共通目標は組が日ごとに変わるので、断られた物も翌日に
-- 当番が来たら送れるよう、送った記録は日ごとに消す (達成済みは週のまま)
local function sent_key(id)
    if group_of == nil then
	build_groups()
    end
    local g = group_of[id]
    if g ~= nil and g.shared ~= nil then
	return os.date("!%Y-%m-%d", os.time() + JST_OFFSET_SEC)
    end
    return period_key(id)
end

local function expire(id)
    local key = period_key(id)
    if key == nil then
	return
    end
    local skey = sent_key(id)
    if sent[id] ~= nil and sent[id] ~= skey then
	sent[id] = nil
    end
    if complete[id] and complete_key[id] ~= key then
	complete[id] = nil
    end
end
local last_sent_at = nil
local last_sent_id = nil
-- 達成済みの記録 (0x112) を受け取ったか。受け取るまでは達成済みが分からない
-- ので何も送らない (ロード直後は次のゾーン移動まで)
local log_received = false
local full_warned = false

-- 0x111 (今の目標) の生データを読む
function M.on_active_packet(data)
    switch_char()
    local prev = active
    active = {}
    for i = 1, MAX_ACTIVE do
	local id, progress = data:unpack('b12b20', 5 + (i - 1) * 4)
	if id ~= nil and id > 0 then
	    active[id] = progress
	end
    end
    -- 計装: AC が送っていない目標が増えたら知らせる。設定していない
    -- 「上位ミッションBF(M)」(3788) が勝手に設定されると報告があったが、
    -- コードにも roe アドオンにも送る経路が無く、ログにも跡が無かった。
    -- いつ・何の後に増えるかを見る (原因が分かったら外す)
    if prev ~= nil then
	for id in pairs(active) do
	    if prev[id] == nil and not sent[id] then
		local res = require 'resources'
		local o = res.roe_objectives[id]
		io_chat.warnf("エミネンス目標: AC が送っていない %s (%d) が増えた (AC が最後に送った: %s)",
			      o ~= nil and o.ja or "?", id, tostring(last_sent_id))
	    end
	end
    end
    -- 消えた目標は達成した (か自分で外した) 物。0x112 が次に届くまで達成済み
    -- が分からないので、今の期間のうちは送らない。枠が空いたので設定を試みる
    if prev ~= nil then
	for id in pairs(prev) do
	    if active[id] == nil then
		complete[id] = true
		complete_key[id] = period_key(id)
		want_check()
	    end
	end
    end
end

-- 0x112 (達成済みの目標のビット列。4 回に分けて 1024 個ずつ届く) の生データを読む
function M.on_log_packet(data)
    switch_char()
    local order = data:unpack('H', 133)
    local bits = { data:unpack(string.rep('b1', 1024), 4) }
    for k, v in ipairs(bits) do
	complete[k - 1 + 1024 * order] = (v == 1)
    end
    log_received = true
    -- 送った記録はここでは消さない (ゾーン移動ごとに届くので、消すと断られた
    -- 目標をエリアを越えるたびに送り直す)。消すのは期間が変わった時だけ
    -- 達成済みの目標は、今の期間のうちは送らない
    for _, id in ipairs(M.ROUTINE) do
	if complete[id] then
	    complete_key[id] = period_key(id)
	end
    end
end

-- アドオンのロード時。直前に届いていた 0x111 を読む (0x112 は届くまで分からない)
function M.load()
    switch_char()
    want_check()
    local last = windower.packets.last_incoming(0x111)
    if last ~= nil then
	M.on_active_packet(last)
    end
    -- ユニティと今週の共通目標の組も、直前に届いたものを読む
    local p061 = windower.packets.last_incoming(0x061)
    if p061 ~= nil then
	M.on_unity_id(packets.parse('incoming', p061)["Unity ID"])
    end
    local p110 = windower.packets.last_incoming(0x110)
    if p110 ~= nil then
	M.on_shared_designator(packets.parse('incoming', p110)["Unity (Shared) designator"])
    end
end

-- 送った / 達成済みの記録と所属ユニティは、キャラごとに持つ (キャラ名 =>
-- 記録)。切り替えて戻った時に、断られた目標をまた送り直さないように。
-- 保存はしないので、アドオンのロードをまたいでは残らない
local char_states = {}

-- 今のキャラの記録に切り替える。ログインの前後にパケットが届く順は
-- 分からないので、パケットを読む前と tick でも確かめる
switch_char = function()
    local player = windower.ffxi.get_player()
    if player == nil or player.name == nil then
	return
    end
    local st = char_states[player.name]
    if st == char_state and st ~= nil then
	return
    end
    if st == nil then
	st = { complete = {}, complete_key = {}, sent = {}, unity_id = nil }
	char_states[player.name] = st
    end
    char_state = st
    complete = st.complete
    complete_key = st.complete_key
    sent = st.sent
    unity_id = st.unity_id
    -- 今の目標と達成済みは、このキャラのパケットが届くまで分からない
    active = nil
    log_received = false
    want_check()
end

-- ログイン時。そのキャラの記録に切り替えて、設定を試みる
function M.login()
    switch_char()
    want_check()
end

local function name_of(id)
    local res = require 'resources'
    local o = res.roe_objectives and res.roe_objectives[id]
    return o ~= nil and o.ja or tostring(id)
end

-- tick から呼ぶ。即時 (sleep しない)。設定を試みる契機 (check) があった時
-- だけ、ROUTINE のうち設定されていない目標を ACCEPT_INTERVAL_SEC ごとに
-- 1 つ設定する。送る物が無くなったら次の契機まで何もしない
function M.tick()
    switch_char()
    local day = os.date("!%Y-%m-%d", os.time() + JST_OFFSET_SEC)
    if check_day ~= day then
	if check_day ~= nil then
	    want_check()  -- デイリー / マンスリー / ユニティ (月曜) のリセット
	end
	check_day = day
    end
    if not check or not M.enabled or active == nil or not log_received then
	return
    end
    local now = os.clock()
    if last_sent_at ~= nil and now - last_sent_at < ACCEPT_INTERVAL_SEC then
	return
    end
    local count = 0
    for _ in pairs(active) do
	count = count + 1
    end
    for _, id in ipairs(M.ROUTINE) do
	expire(id)
	if active[id] == nil and not complete[id] and not sent[id] and acceptable(id) then
	    if count >= MAX_ACTIVE then
		check = false
		if not full_warned then
		    full_warned = true
		    io_chat.warnf("エミネンス目標: 枠がいっぱいなので %s を設定しない",
				  name_of(id))
		end
		return
	    end
	    packets.inject(packets.new('outgoing', 0x10C, { ['RoE Quest'] = id }))
	    sent[id] = sent_key(id) or true
	    last_sent_at = now
	    last_sent_id = id
	    io_chat.infof("エミネンス目標: %s (%d) を設定する", name_of(id), id)
	    return
	end
    end
    check = false  -- 送る物は無い
    full_warned = false
end

-- 目標を達成した。0x111 が来ないままでも枠が空いた事に気付けるように
incoming_text.add_listener("を達成しました。", function(text)
    if text:find("エミネンス・レコード", 1, true) then
	want_check()
    end
end)

-- それでも断られた時は、どの目標かを知らせる (ROUTINE を見直す材料)。
-- 断られた目標は、次の期間まで (周期の無い物は次の 0x112 まで) 送らない
incoming_text.add_listener("現在、この目標を受領することはできません", function()
    if last_sent_id ~= nil and last_sent_at ~= nil and os.clock() - last_sent_at < 5 then
	io_chat.warnf("エミネンス目標: %s (%d) は受領できなかった",
		      name_of(last_sent_id), last_sent_id)
	last_sent_id = nil
    end
end)

-- ac roe: ROUTINE の目標の状態を表示する
function M.show()
    local shared = "?"
    local cur, guessed = current_shared()
    if cur ~= nil then
	shared = string.char(65 + cur)..(guessed and " (日付から計算)" or "")
    elseif shared_designator_raw ~= nil then
	shared = "? (値 "..tostring(shared_designator_raw)..")"
    end
    io_chat.infof("エミネンス目標の自動設定: %s ユニティ ID %s 今週の共通 %s",
		  M.enabled and "on" or "off", tostring(unity_id), shared)
    if not log_received then
	io_chat.info("  達成済みの記録 (0x112) がまだ届いていないので設定しない (次のゾーン移動まで)")
    end
    if not check then
	io_chat.info("  次の契機 (ログイン・目標の達成・日付の変わり目) まで設定しない")
    end
    if active == nil then
	io_chat.info("  今の目標がまだ分からない (0x111 が届いていない)")
    end
    for _, id in ipairs(M.ROUTINE) do
	local state
	if active ~= nil and active[id] ~= nil then
	    state = "設定済み 進捗 "..active[id]
	elseif complete[id] then
	    state = "達成済み"
	elseif sent[id] then
	    state = "設定を送った (反映待ち)"
	else
	    local ok, why = acceptable(id)
	    state = ok and "未設定" or ("受領できない: "..why)
	end
	io_chat.printf("  %d %s: %s", id, name_of(id), state)
    end
end

return M
