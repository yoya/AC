-- タスクスケジューラ

local M = {}
-- このファイルの中だけで使う関数。定義 (function 名前) より前で使う所が
-- あるので、先に local で宣言しておく (グローバルにしない)
local assert_level, assert_task, task_contain, task_equal, task_index

local control = require 'control'
local command = require 'command'
local ac_record = require 'ac/record'
local ac_ability = require 'ac/ability'
local ws = require 'ws'
local incoming_text = require 'incoming/text'

-- 優先度別、タスク
-- 優先度
local PRIORITY_FIRST  = 1
M.PRIORITY_TOP    = 1  -- 最優先。スタンや緊急ケアル
M.PRIORITY_HIGH   = 2  -- 優先度高。サイレス。MB, WS
M.PRIORITY_MIDDLE = 3  -- 優先度中。デバフ。通常ケアル
M.PRIORITY_LOW    = 4  -- 優先度低。バフ。通常の魔法、遠隔武器
local PRIORITY_LAST  = 4
local task_table = {
    [M.PRIORITY_TOP]    = {},
    [M.PRIORITY_HIGH]   = {},
    [M.PRIORITY_MIDDLE] = {},
    [M.PRIORITY_LOW]    = {},
}
--ex) [M.PRIORITY_HIGH]   = { task1, task2, ... },

local task_period_table = {}
-- 次のタスクを送ってよい時刻。最後に送ったタスクの duration で決まる
local tick_next_time = os.clock()
-- 時刻はすべて os.clock() (秒未満まで測れる壁時計。実機確認済み)。
-- os.time() は 1 秒単位なので、duration=2 が 1〜3 秒にばらついていた
-- ex) command => { time=次に実行できる時刻, eachfight=戦闘毎にリセットするか }

-- new_task
---  command: コマンド。/input  挑発 <t> 等々
---  delay 開始するまでの遅延
---  duration: command にかかる時間
---  period: 同じ command を次に実行できるまでの時間
---  eachfight: 戦闘毎に period をリセットするか否か
M.new_task = function(cmd, delay, duration, period, eachfight)
    local t = {command=cmd, delay=delay, duration=duration, period=period,
	       eachfight=eachfight}
    assert_task(t)
    return t
end

function assert_task(task)
    assert(type(task.command) == "string", "command need to be a string: "..task.command)
    assert(type(task.delay) == "number", "delay need to be a number: "..task.command)
    assert(type(task.duration) == "number", "duration need to be a number: "..task.command)
    assert(type(task.period) == "number", " period need to be a number: "..task.command)
    assert(type(task.eachfight) == "boolean", "eachfight need to be a boolean: "..task.command)
end

function assert_level(level)
    assert(PRIORITY_FIRST <= level and level <= PRIORITY_LAST, "unknown level: "..level)
end

M.all_clear = function()
    for level = PRIORITY_FIRST, PRIORITY_LAST do
	task_table[level] = {}
    end
end

M.all_reset = function()  -- 再使用タイマーのリセット
    task_period_table = {}
end

M.reset_by_fight = function()
    -- eachfight が true のタスクをキューから外し、再使用タイマーをリセットする
    -- (prob.lua が新しい戦闘用に積み直す)
    -- 実行済みのタスクはキューに残っていないので、再使用タイマー側を走査する
    local now = os.clock()
    for _, p in pairs(task_period_table) do
	if p.eachfight == true then
	    p.time = now - 1
	end
    end
    for level = PRIORITY_FIRST, PRIORITY_LAST do
	local tasks = task_table[level]
	-- table.remove するので後ろから回す
	for i = #tasks, 1, -1 do
	    if tasks[i].eachfight == true then
		table.remove(tasks, i)
	    end
	end
    end
end

function task_equal(task1, task2)
    return task1.command == task2.command
end

function task_index(level, task)
    for i, t in ipairs(task_table[level]) do
	if task_equal(t, task) then
	    return i
	end
    end
    return 0  -- 1 origin なので 0 を非存在とする
end

function task_contain(level, task)
    if task_index(level, task) > 0 then
	return true
    end
    return false
end

-- タスク追加
function M.set_task(level, task)
    assert_level(level)
    assert_task(task)
    if task_contain(level, task) == true then  -- 重複避け
	return false
    end
    table.insert(task_table[level], task)
    local c = task.command
    local t = os.clock() + task.delay
    local p = task_period_table[c]
    if p == nil then
	task_period_table[c] = { time=t, eachfight=task.eachfight }
    else
	-- delay は2回目以降も効かせる。ただし再使用待ちを縮めはしない
	if p.time < t then
	    p.time = t
	end
	p.eachfight = task.eachfight
    end
    return true
end

-- タスク削除
function M.remove_task(level, task)
    assert_level(level)
    assert_task(task)
    local i = task_index(level, task)
    if i > 0 then
	table.remove(task_table[level], i)
    end
    return i
end

function M.reset_task(level, task)
    local i = task_index(level, task)
    if i > 0 then
	table.remove(task_table[level], i)
	task_period_table[task.command] = nil  -- 再使用タイマーをリセット
    end
    return i
end

-- 頭が // のコマンドは chat に流さず、ここに登録された関数を呼ぶ。
-- 登録するのは呼ぶ側 (ジョブやコンテンツ) なので、task は中身を知らずに済む。
-- prefix は前方一致。重複しない名前を付けること
M.command_handlers = {}

function M.add_command_handler(prefix, fn)
    assert(string.find(prefix, '//', 1, true) == 1,
	   "prefix need to start with //: "..prefix)
    assert(type(fn) == "function", "fn need to be a function: "..prefix)
    M.command_handlers[prefix] = fn
end

-- 一致したら prefix より後ろを渡して呼ぶ。呼んだら true
local function call_command_handler(c)
    for prefix, fn in pairs(M.command_handlers) do
	if string.find(c, prefix, 1, true) == 1 then
	    fn(string.sub(c, #prefix + 1))
	    return true
	end
    end
    return false
end

local PRIORITY_SIMPLE = M.PRIORITY_MIDDLE
-- ある程度決め打ちの設定でタスク生成
function M.set_task_simple(c, delay, duration)
    local level = PRIORITY_SIMPLE
    -- command, delay, duration, period, eachfight
    local t = M.new_task(c, delay, duration, 10, false)
    M.set_task(level, t)
end

function M.remove_task_simple(c)
    local level = PRIORITY_SIMPLE
    -- command, delay, duration, period, eachfight
    local t = M.new_task(c, 0, 0, 0, false)
    M.remove_task(level, t)
end

function M.set_task_ex(c, params)
    local level = params.level or PRIORITY_SIMPLE
    local delay = params.delay or 0
    local duration = params.duration or 2
    local period = params.period or 10
    local eachfight = params.eachfight  or false
    local t = M.new_task(c, delay, duration, period, eachfight)
    M.set_task(level, t)
end

function M.remove_task_ex(c)
    for level = PRIORITY_FIRST, PRIORITY_LAST do
	local t = M.new_task(c, 0, 0, 0, false)
	M.remove_task(level, t)
    end
end

M.init = function()
    task_table = {
	[M.PRIORITY_TOP]    = {},
	[M.PRIORITY_HIGH]   = {},
	[M.PRIORITY_MIDDLE] = {},
	[M.PRIORITY_LOW]    = {},
    }
end

-- 優先順の高い方から、1つだけタスクを取得
-- 再使用タイマーが明けたタスクのうち ready(command) が false のものは、
-- キューから捨てて次を探す (再使用タイマーは進めない)。残しておくと、待っている
-- 間に条件が消えても後で古いタスクが発動するので、まだ要るなら呼ぶ側が積み直す
function M.get_task(ready)
    local now = os.clock()
    for level = PRIORITY_FIRST, PRIORITY_LAST do
	local tasks = task_table[level]
	local i = 1
	while i <= #tasks do
	    local task = tasks[i]
	    local c = task.command
	    local p = task_period_table[c]
	    if p == nil or p.time <= now then
		if ready == nil or ready(c) then
		    task_period_table[c] = { time=now + task.period,
					     eachfight=task.eachfight }
		    table.remove(tasks, i)
		    return level, task
		end
		table.remove(tasks, i)
	    else
		i = i + 1
	    end
	end
    end
    return 0, nil
end

-- 詠唱が中断/失敗した自動の魔法を、少し置いて 1 回だけ唱え直す。
-- 手で唱えた魔法はここを通らないので対象外
local MAGIC_RETRY_DELAY = 5
local last_magic = nil     -- 最後に送った /ma のタスク { level, task, time }
local casting_magic = nil  -- 詠唱中の last_magic。手で唱えた魔法なら nil

-- 計装: 詠唱にかかった時間と duration の余り (ac task stat)。
-- 詠唱の完了で duration を切り上げる前に、完了の後どれだけ空ければ
-- 「魔法を唱えることができない」にならないかを確かめる。
-- command => { n=完了数, cast_sum, cast_max (送信→完了の秒),
--              slack_sum, slack_min (完了の時に残っていた duration の秒),
--              interrupted=中断数 }
local magic_stat = {}
local fail_gaps = {}  -- 「唱えることができない」が出た時、直前の完了から何秒か
local last_done_at = nil

local function magic_stat_of(c)
    local st = magic_stat[c]
    if st == nil then
	st = { n=0, cast_sum=0, cast_max=0, slack_sum=0, slack_min=math.huge,
	       interrupted=0 }
	magic_stat[c] = st
    end
    return st
end

-- 詠唱や WS の最中は、完了か中断が届くまで次を送らない。duration は送信
-- からの秒なので、WS の構えが長い時や duration 0 の魔法では、まだ最中なのに
-- 次を送っていた (ac task stat のログ)。届かなかった時にいつまでも止まらない
-- よう、上限を置く
local IN_ACTION_MAX_SEC = 8
local function hold_in_action(now)
    local t = now + IN_ACTION_MAX_SEC
    if t > tick_next_time then
	tick_next_time = t
    end
end

-- 自分の詠唱が始まった (0x028)。last_magic の魔法かを確かめる
function M.on_magic_start(spell_ja)
    hold_in_action(os.clock())
    casting_magic = nil
    if last_magic ~= nil and os.clock() - last_magic.time < 10 and
	string.find(last_magic.task.command, '/ma '..spell_ja..' ', 1, true) then
	casting_magic = last_magic
    end
end

-- 自分の詠唱が完了・中断した後、次のタスクを送るまで空ける秒。
-- ac task stat の実測で、完了から 1.7〜3.0 秒後に送った魔法が
-- 「魔法を唱えることができない」になっていた。余裕を足して 3.5 秒
local POST_CAST_SEC = 3.5

-- 次のタスクを送ってよい時刻を「今から POST_CAST_SEC 後」に置き直す。
-- duration は魔法ごとの決め打ちで、完了の時点で平均 2〜13 秒余っていた
-- (縮める)。逆に 3 秒未満しか残っていない魔法もあった (延ばす)。
-- 完了・中断が届かなかった時は、今まで通り duration で動く。
-- WS の完了でも同じだけ空ける (WS の後に足りるかは ac task stat で確かめる)
local function settle_after_action(now)
    tick_next_time = now + POST_CAST_SEC
end

-- 自分の WS の構えを最後に受け取った時刻 (os.clock)。WS を送った後に
-- 構えが来たかを見るのに使う (job/THF)
M.last_ws_start_at = nil

-- 自分の WS の構え (0x028 category 7)
function M.on_ws_start()
    local now = os.clock()
    M.last_ws_start_at = now
    hold_in_action(now)
end

-- 自分の WS の完了 (0x028 category 3)
function M.on_ws_done()
    local now = os.clock()
    last_done_at = now
    settle_after_action(now)
end

-- 自分の詠唱が完了した (0x028 category 4)。手で唱えた魔法や、
-- role/Healer のように task を通さずに送った魔法も含む
function M.on_magic_done()
    local now = os.clock()
    last_done_at = now
    local m = casting_magic
    casting_magic = nil
    if m ~= nil then
	-- 計装は置き直す前の duration で数える
	local st = magic_stat_of(m.task.command)
	local cast = now - m.time
	local slack = tick_next_time - now
	st.n = st.n + 1
	st.cast_sum = st.cast_sum + cast
	st.cast_max = math.max(st.cast_max, cast)
	st.slack_sum = st.slack_sum + slack
	st.slack_min = math.min(st.slack_min, slack)
    end
    settle_after_action(now)
end

function M.stat_show()
    local io_chat = require('io/chat')
    io_chat.info("task stat: /ma ごとの 送信→完了 と、完了時に残っていた duration")
    for c, st in pairs(magic_stat) do
	if st.n > 0 then
	    io_chat.printf("  %s n=%d cast(avg/max)=%.1f/%.1f slack(avg/min)=%.1f/%.1f 中断=%d",
			   c, st.n, st.cast_sum / st.n, st.cast_max,
			   st.slack_sum / st.n, st.slack_min, st.interrupted)
	else
	    io_chat.printf("  %s n=0 中断=%d", c, st.interrupted)
	end
    end
    local gaps = {}
    for _, g in ipairs(fail_gaps) do
	table.insert(gaps, string.format("%.1f", g))
    end
    io_chat.infof("「唱えることができない」直前の完了からの秒: %s",
		  #gaps > 0 and table.concat(gaps, " ") or "なし")
end

function M.stat_reset()
    magic_stat = {}
    fail_gaps = {}
end

local function retry_magic(m, reason)
    if m.task.retried then
	return
    end
    local c = m.task.command
    local t = M.new_task(c, MAGIC_RETRY_DELAY, m.task.duration,
			 m.task.period, m.task.eachfight)
    t.retried = true
    -- 実行時に付いた再使用待ちを置き直す。同じコマンドがキューに
    -- 残っていて set_task が重複で弾いても、5 秒後に動くように
    task_period_table[c] = { time=os.clock() + MAGIC_RETRY_DELAY,
			     eachfight=t.eachfight }
    M.set_task(m.level, t)
    if control.debug then
	local io_chat = require('io/chat')
	io_chat.infof("%s: %d秒後に再実行 %s", reason, MAGIC_RETRY_DELAY, c)
    end
end

-- 自分の詠唱が中断された (0x028)
function M.on_magic_interrupted()
    settle_after_action(os.clock())
    local m = casting_magic
    casting_magic = nil
    if m ~= nil then
	local st = magic_stat_of(m.task.command)
	st.interrupted = st.interrupted + 1
	retry_magic(m, "詠唱中断")
    end
end

-- 詠唱の失敗。詠唱が始まる前に弾かれるので 0x028 は来ず、どの魔法かも
-- 分からない。送った直後に届いた時だけ、最後に送った魔法の失敗とみなす
incoming_text.add_listener("魔法を唱えることができない", function()
    if last_done_at ~= nil and os.clock() - last_done_at < 10 then
	table.insert(fail_gaps, os.clock() - last_done_at)
    end
    local m = last_magic
    if m == nil or os.clock() - m.time > 3 then
	return
    end
    last_magic = nil  -- 同じ失敗で二度積まない
    retry_magic(m, "詠唱失敗")
end)

-- 最後に送ったタスクの duration の内か。詠唱やアビの最中を表す
function M.busy()
    return os.clock() < tick_next_time
end

-- task を通さずに送ったコマンド (role/Healer のケアル等) の後、sec 秒は
-- 次のタスクを送らない。詠唱中に次の魔法を送ると失敗する。
-- busy() も真になるので、その間は戦闘中の移動も止まる (battle/melee)
-- 他にする事が無いか。送った後の待ち (busy) が終わっていて、積んであるタスクが
-- どれも再使用待ちの最中 (今は送れない) なら true。get_task と同じ見方
function M.idle()
    if M.busy() then
	return false
    end
    local now = os.clock()
    for level = PRIORITY_FIRST, PRIORITY_LAST do
	for _, t in ipairs(task_table[level]) do
	    local p = task_period_table[t.command]
	    if p == nil or p.time <= now then
		return false
	    end
	end
    end
    return true
end

function M.hold(sec)
    local t = os.clock() + sec
    if t > tick_next_time then
	tick_next_time = t
    end
end

-- sec 秒は次のタスクを送らない。hold と違い busy() は真にしない。
-- レベル上げのリーダーが敵を見つけた時、自己強化より先に殴りかかるのに使う
-- (強化を送ると busy() の間 /attack on を送れず、殴り始めが遅れる)
local defer_until = 0
function M.defer(sec)
    local t = os.clock() + sec
    if t > defer_until then
	defer_until = t
    end
end

M.tick = function()
    local now = os.clock()
    if now < tick_next_time or now < defer_until then
	return
    end
    local level, task = M.get_task(ac_ability.usable)
    if task == nil then
	return
    end
    local c = task.command
    -- auto run の時。/ma の command は実行せず set_task し直す
    -- windower.ffxi.run(false)
    -- runner.wait(0.25)
    -- io_chat.print("TASK command:"..task.command, task.duration)
    -- // のコマンドも出す。失敗メッセージとの突き合わせに使う
    if control.debug then
	local io_chat = require('io/chat')
	io_chat.printf("[%s]task.command: %s (duration %s)", os.date("%X"), c,
		       tostring(task.duration))
    end
    local sent = true  -- false なら何も送っていないので duration を待たない
    local o = string.find(c, '//')  -- 頭が // のコマンドは特別扱い
    if o == nil or o > 1 then
	command.send(c)
	if string.find(c, '/ma ', 1, true) then
	    last_magic = { level=level, task=task, time=now }
	end
    else
	-- 以下の3つは add_command_handler ができる前からあるもの。
	-- 新しいものはこちらに足さず、登録側で add_command_handler を使う
	if call_command_handler(c) then
	    do end
	elseif string.find(c, '//echo ') == 1 then
	    local io_chat = require('io/chat')
	    io_chat.set_next_color(5)
	    io_chat.print(string.sub(c, 8))
	elseif string.find(c, '//record char') == 1 then
	    -- print("//record char")
	    ac_record.record_char()
	elseif string.find(c, '//ws exec') == 1 then
	    -- WS を撃った直後に 3 秒周期の要求がもう一度来て、TP 不足で何も
	    -- しない事が 4 割あった。その時も 3 秒待つと挑発や JA が遅れる
	    sent = ws.exec()
	else
	    local io_chat = require('io/chat')
	    io_chat.warnf("task: unknown // command: %s", c)
	end
    end
    if sent then
	tick_next_time = now + task.duration
    end
    -- print("tick_next_time", tick_next_time, task.duration, c)
end

function M.print()
    local io_chat = require('io/chat')
    io_chat.set_next_color(5)
    io_chat.print("=== task print")
    for l, taskArr in pairs(task_table) do
	io_chat.set_next_color(6)
	io_chat.print("level:"..l)
	for i, task in ipairs(taskArr) do
	    local c = task.command
	    local p = task_period_table[c]
	    io_chat.print(task, p == nil or p.time <= os.clock())
	end
    end
end

return M
