-- 換金(エミネンス、ユニティポイント)
-- zone:256 西アドゥリンでは自動で有効化

local M = {}

local utils = require 'utils'
local runner = require 'runner'
local command = require 'command'
local keyboard = require 'keyboard'
local push_keys = keyboard.push_keys
local io_chat = require 'io/chat'

local ac_char = require("ac/char")
local acitem = require 'item'
local incoming_text = require 'incoming/text'
local pstatus = require 'player_status'
local control = require 'control'

function M.tick(player)
end

M.eminence_point_redeem_enable = true
M.unity_point_redeem_enable = true

function M.contents_in(player)
    print("contents/redeem.contents_in")
    M.eminence_point_redeem_enable = true
    M.unity_point_redeem_enable = true
end

function M.login()
    -- 交換できるかはキャラ毎。同じウィンドウで前のキャラが週の上限に
    -- 当たった (false にした) のを持ち越すと、次のキャラがユニティ交換に
    -- 行かずモグハウスに戻っていた
    M.eminence_point_redeem_enable = true
    M.unity_point_redeem_enable = true
    print("モグハウスなら西アドゥリンへ移動")
    runner.wait(16)
    command.send('ac house west')
end

function M.logout()
    print("交換作業:次のキャラへ")
    runner.wait(7)
    push_keys({"down"})
    runner.wait(1)
    push_keys({"enter"})
    runner.wait(1)
    push_keys({"enter"})
end

-- 買い終わった後、Defliaa の方へ走り出す。売る物を持っていれば、
-- 西アドゥリンの tick が Defliaa まで連れて行って売り、「all売却 end」で
-- 次の行き先を決める
local ACHERON_SHIELD = 12385  -- sparks で買う物
-- 1 個の値段 (addons/sparks/map.lua の Cost)。これより少ないとガルカへ
-- 行っても買えず、無駄に往復する
local ACHERON_SHIELD_COST = 2755
-- 向かう先は、tick が引き継ぐ線 (x > 25.5) より先の点にする。線の手前
-- (x=24) を目指していた時は、越えると向きが反転して x=24 の辺りを行き来し、
-- 線に届かない事があった (Paupan 12-21)。(33,-121) は def2emi のルート上の点
local function run_to_defliaa()
    local me = windower.ffxi.get_mob_by_target("me")
    windower.ffxi.run(33 - me.x, -121 - me.y)
end

-- run を 1 回出すだけだと、たまに動かず立ち尽くす。sparks は最後の購入の
-- パケットを処理する時に「Sparks Buying Finished.」を出すので、その時は
-- まだ NPC とのイベント中で、出した run が効かない (推測。ログでは確認して
-- いない)。イベントが終わって待機になるまで待ち、西アドゥリンの tick が
-- 引き継ぐ位置 (zone/256 の me.x > 25.5) に着くまで run を出し直す。
-- 優先度は LOW。tick が起動する売却 (MIDDLE) が来たらそちらに譲る
local DEFLIAA_TICK_X = 25.5
local GO_DEFLIAA_RETRY = 40   -- 0.5 秒おき = 20 秒
local function go_to_defliaa()
    -- 移動のレーン (MIDDLE) がまだ走っている事がある。start は断られて
    -- 何も起きないので、空くまで待つ start_wait を使う
    runner.start_wait("redeem go defliaa", function()
	for i = 1, GO_DEFLIAA_RETRY do
	    local me = windower.ffxi.get_mob_by_target("me")
	    local player = windower.ffxi.get_player()
	    if me == nil or player == nil then
		return
	    end
	    if me.x > DEFLIAA_TICK_X then
		return
	    end
	    if player.status == pstatus.IDLE then
		run_to_defliaa()
	    end
	    if control.debug then
		io_chat.printf("Defliaa へ: x=%.1f y=%.1f (%d/%d)",
			       me.x, me.y, i, GO_DEFLIAA_RETRY)
	    end
	    runner.wait(0.5)
	end
	io_chat.warn("Defliaa へ着かなかった (x が 25.5 を超えない)")
    end, { priority = runner.PRIORITY_LOW })
end

-- エミネンスが足りなかった後の行き先。これまでは交換を無効にするだけで、
-- 次に進むきっかけが無く、Eternal Flame の前で止まっていた。
-- 途中まで買えていたら、買い終わった時と同じく Defliaa へ走って売る
-- (売らずにモグハウスへ戻っていた)。1 個も買えていなければ売る物が無く、
-- tick が Defliaa へ連れて行かないので、ここで次の行き先へ移動する。
-- ルートは今いる場所に一番近い点から走るので、Defliaa 発のルートを使える。
-- 同じ事を表すメッセージが続けて届く事があるので、10 秒以内は 1 回だけ
local NOT_ENOUGH_DEBOUNCE_SEC = 10
local not_enough_at = nil

local function after_eminence_not_enough()
    local now = os.clock()
    if not_enough_at ~= nil and now - not_enough_at < NOT_ENOUGH_DEBOUNCE_SEC then
	return
    end
    not_enough_at = now
    if acitem.inventory_has_item(ACHERON_SHIELD) then
	go_to_defliaa()
    elseif M.unity_point_redeem_enable and ac_char.unity_point() > 9 then
	command.send("ac move def2nuna")  -- ユニティポイント交換へ
    else
	command.send("ac move def2mog")   -- モグハウスへ
    end
end

function M.incoming_text_handler(text)
    if M.parent.type ~= M.parent.Redeem then
	return
    end
    local me = windower.ffxi.get_mob_by_target("me")
    local eminence_point = ac_char.eminence_point()
    local unity_point = ac_char.unity_point()
    -- エミネンス交換後
    if string.contains(text, "sparks to purchase:") then
	--push_keys({1, "escape", "escape"})
	push_keys({1, "numpad*"}) -- lock を外す
    elseif string.contains(text, "Sparks Buying Finished.") or
	string.contains(text, "アイテムを整理した後") then
	go_to_defliaa()
    elseif string.contains(text, "You do not have enough sparks.") or
	string.contains(text, "エミネンスが足りません") or
	string.contains(text, "アイテム等の交換に使用できるエミネンスポイントは、") then
	M.eminence_point_redeem_enable = false
	after_eminence_not_enough()
    elseif string.contains(text, "いくつ交換するにゃぁ？") then
	M.eminence_point_redeem_enable = true -- まだ交換できるので戻す
    elseif string.contains(text, "all売却 end") then
	utils.target_lockon(false)  -- ロックオンしてたら外す
	local dest
	if M.eminence_point_redeem_enable and
	    eminence_point >= ACHERON_SHIELD_COST then
	    dest = "def2emi"
	elseif M.unity_point_redeem_enable and unity_point > 9 then
	    dest = "def2nuna"
	else
	    dest = "mog"
	end
	if control.debug then
	    io_chat.printf("売却後の行き先: %s (EMI %s %s, UNI %s %s)", dest,
			   tostring(M.eminence_point_redeem_enable), eminence_point,
			   tostring(M.unity_point_redeem_enable), unity_point)
	end
	if dest == "def2emi" then
	    command.send("ac move def2emi")
	elseif dest == "def2nuna" then
	    command.send("ac move def2nuna")
	else
	    -- モグハウスに行く
	    --windower.ffxi.run(26 - me.x, -128 - me.y)
	    windower.ffxi.run(23 - me.x, -126 - me.y)
	end
    --elseif string.contains(text, "まいどありにゃ〜") then
    elseif string.contains(text, "まいどありにゃ") then
	push_keys({3, "escape", "escape"})  -- 選択肢メニューを消す
	command.send("ac move -def2nuna")
    elseif string.contains(text, "次週までアイテムおよび特殊素材の交換が制限されます。") then
	M.unity_point_redeem_enable = false
    elseif string.contains(text, "はにゃあ？") then
	if not M.unity_point_redeem_enable then
	    io_chat.warn("ユニティ交換はもう終わってます")
	end
	if unity_point < 10 then
	    io_chat.warn("ユニティポイントが足りません", unity_point)
	    M.unity_point_redeem_enable = false
	    return
	end
	local n = acitem.inventory_freespace_num()
	local exchange_point = n * 99
	if unity_point < exchange_point then
	    exchange_point  = unity_point
	end
	if 5000 < exchange_point then
	    exchange_point = 5000
	end
	local unity_point_div_10 = math.floor(ac_char.unity_point()/10)
	if unity_point_div_10 < exchange_point then
	    exchange_point = unity_point_div_10
	end
	-- 交換のメニュー操作。tick やレーンの処理とぶつからないよう、レーンの
	-- 中断不可ジョブにする (その間 tick は体を動かさない)
	runner.start_wait("redeem unity", function()
	    push_keys({1, "right", "down", "enter"}) -- どうする？
	    push_keys({2, "right", "right", "right", "enter"}) -- 次へ進む
	    -- 個数を聞かれるか、1 個しか交換できずにすぐ値段を言われるかを見る
	    -- 個数を聞く時に上限も言う「いくつ交換するにゃあ？(1～1976まで)」。
	    -- 今週の残り (UNI) で決まり、持てる数より少ない事がある。超えた
	    -- 数を打つと「今週は、あと…UNIまで」と断られる (Paupan 12-11)
	    local ask_count = { arrived = false, max = nil }
	    ask_count.idx = incoming_text.add_listener("いくつ交換するにゃあ",
						       function(t)
		ask_count.arrived = true
		ask_count.max = tonumber(string.match(t, "(%d+)まで"))
	    end)
	    local price = incoming_text.watch("お代は")
	    push_keys({2, "right", "down", "down", "enter"}) -- プライズパウダー
	    local selected_at = os.clock()  -- 選ぶキー操作が終わった時刻
	    io_chat.info("ユニティポイント交換額", exchange_point)
	    runner.wait_until(function()
		return ask_count.arrived or price.arrived
	    end, 5)
	    incoming_text.remove_listener(ask_count.idx)
	    incoming_text.remove_listener(price.idx)
	    if price.arrived and not ask_count.arrived then
		-- 1 個しか交換できない時は個数を聞かれず「お代は 10UNI」になる。
		-- 個数の入力を飛ばして、そのまま 1 個受け取る (はい を選ぶ)
		io_chat.info("ユニティポイント交換: 1 個だけ交換する")
		runner.wait(1)
		push_keys({"enter", "up", "enter"})
		return
	    end
	    local count = exchange_point
	    if ask_count.max ~= nil and ask_count.max < count then
		io_chat.info("ユニティポイント交換: 上限が "..ask_count.max..
			     " なので、それだけ交換する")
		count = ask_count.max
	    end
	    -- 個数の入力。今まで選んでから 3 秒待っていたので、それより早くはしない
	    runner.wait(math.max(0, 3 - (os.clock() - selected_at)))
	    for c in tostring(count):gmatch(".") do
		-- io_chat.print(c)
		-- push_keys({c}) -- これで数字入力できない。
		M.dialog_keyinput(c)
		runner.wait(0.5)
	    end
	    runner.wait(1)
	    push_keys({"enter"})  -- ダミー (これないと動かない)
	    runner.wait(1)  -- <= まだ縮められるかも？
	    push_keys({"enter"})
	    runner.wait(1)  -- <= まだ縮められるかも？
	    push_keys({"enter", "up", "enter"})
	end, {interruptible = false})
    end
end

function M.dialog_keyinput(c)
    -- command.send("keyboard_sendstring "..c)  -- say で出ちゃった
    command.send("keyboard_type "..c)
end

return M
