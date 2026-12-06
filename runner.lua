-- 実行レーン。キャラを操作する処理 (入力・キー・ターゲット・移動) を
-- 同時に 1 本だけ走らせる。方針は ARCHITECTURE.md §3
--
--   runner.start("売却", function()
--       ...
--       runner.wait(1)
--       if not runner.wait_until(function() return menu_opened end, 3) then
--           return
--       end
--   end, {priority=runner.PRIORITY_LOW, interruptible=false})
--
-- fn は自前の coroutine の中で動かす。runner.wait はそこから yield し、
-- 外側 (Windower の coroutine) が代わりに sleep して再開する。中断されたら
-- 再開しないだけなので、fn の側で中断を調べる必要はない。

local M = {}

-- 優先度。task.lua と同じ並び (小さいほど強い)
M.PRIORITY_TOP    = 1
M.PRIORITY_HIGH   = 2
M.PRIORITY_MIDDLE = 3
M.PRIORITY_LOW    = 4

-- Windower に触る所はここに集める。テストで差し替える
local platform = {
    schedule = function(fn) coroutine.schedule(fn, 0) end,
    sleep = function(sec) coroutine.sleep(sec) end,
    clock = os.clock,
    log = function(fmt, ...)
	require('io/chat').warnf(fmt, ...)
    end,
}

function M.set_platform(p)
    for k, v in pairs(p) do
	platform[k] = v
    end
end

local WAIT = {}  -- runner.wait の yield の目印

-- レーンの外の wait を見張る関数 (ac tick stat の計装用)。nil で外す
local wait_observer = nil
function M.set_wait_observer(fn)
    wait_observer = fn
end

local seq = 0
local current = nil  -- { id, name, priority, interruptible, co, started }
-- レーンで動かした coroutine。中断済みのものも含む
local lane_cos = setmetatable({}, {__mode = "k"})

-- job の後始末。終わり方 (完了・エラー・中断・横取り) によらず 1 回だけ。
-- 中断された job は二度と再開しないので、fn の末尾に書いた後始末
-- (run(false) など) は実行されない。そういうものは opts.on_end に書く
local function finish(job)
    if current == job then
	current = nil
    end
    if job.ended then
	return
    end
    job.ended = true
    if job.on_end ~= nil then
	local ok, err = pcall(job.on_end)
	if not ok then
	    platform.log("runner: %s の後始末がエラー: %s", job.name, tostring(err))
	end
    end
end

-- job が中断されていなければ再開し続ける。外側の coroutine で動く
local function drive(job)
    while current == job do
	local ok, a, b = coroutine.resume(job.co)
	if not ok then
	    platform.log("runner: %s がエラーで止まった: %s", job.name, tostring(a))
	    break
	end
	if coroutine.status(job.co) == "dead" then
	    break
	end
	if a ~= WAIT then
	    -- runner.wait 以外の yield。Windower の coroutine.sleep を直接呼ぶと
	    -- ここに来る。渡ってくるのは秒数ではなく userdata 1 つ (実機確認済み)
	    -- なので、こちらで代わりに寝ることができない。止めて知らせる
	    platform.log("runner: %s が想定外の yield をした: %s(%s), %s(%s)",
			 job.name, type(a), tostring(a), type(b), tostring(b))
	    break
	end
	platform.sleep(b)
    end
    finish(job)
end

-- 起動できたら true。走っているものより強くなければ false (積まない)。
-- opts.priority, opts.interruptible, opts.on_end (後始末。finish 参照)
function M.start(name, fn, opts)
    opts = opts or {}
    local priority = opts.priority or M.PRIORITY_MIDDLE
    if current ~= nil then
	if not current.interruptible or priority >= current.priority then
	    return false
	end
	-- current から外せば、前の job は次に起きた時に再開されない
	finish(current)
    end
    seq = seq + 1
    local job = {
	id = seq,
	name = name,
	priority = priority,
	interruptible = opts.interruptible ~= false,
	co = coroutine.create(fn),
	started = platform.clock(),
	on_end = opts.on_end,
	ended = false,
    }
    lane_cos[job.co] = true
    current = job
    platform.schedule(function() drive(job) end)
    return true
end

-- 一度きりの要求 (コマンド、テキストへの反応、ゾーン移動後の自動ルート) 用。
-- start と違い、レーンが空くまで最大 timeout 秒 (既定 30) 待ってから起動する。
-- 拒否すると要求がそのまま失われるため。毎 tick 呼び直すものは start を使う。
-- 待つのは呼んだ coroutine なので、レーンの外 (event のハンドラ等) から呼ぶ。
-- レーンのジョブの中から呼んだ時は、待つと自分を待つことになるので、
-- その場で fn を実行する (そのジョブの一部になる)。
-- 起動 (または実行) したら true、時間切れなら false
function M.start_wait(name, fn, opts, timeout)
    opts = opts or {}
    if lane_cos[coroutine.running()] then
	fn()
	if opts.on_end ~= nil then
	    opts.on_end()
	end
	return true
    end
    local deadline = platform.clock() + (timeout or 30)
    local told = false
    while not M.start(name, fn, opts) do
	if platform.clock() >= deadline then
	    platform.log("runner: %s が終わらないので %s を起動しない",
			 tostring(M.current()), name)
	    return false
	end
	if not told then
	    told = true
	    platform.log("runner: %s が終わるのを待ってから %s を起動する",
			 tostring(M.current()), name)
	end
	platform.sleep(0.2)
    end
    return true
end

-- 走っているものを中断する。force なら interruptible=false のものも止める。
-- 止めたら true
function M.cancel(force)
    if current == nil then
	return false
    end
    if not current.interruptible and not force then
	return false
    end
    finish(current)
    return true
end

function M.busy()
    return current ~= nil
end

-- 中断できないもの (メニューやトレードなどの UI 操作) が走っているか。
-- その間 tick は体を動かす処理をしない (AC.lua の tick_serial)
function M.exclusive()
    return current ~= nil and not current.interruptible
end

-- 走っているものの名前・優先度・経過秒。無ければ nil
function M.current()
    if current == nil then
	return nil
    end
    return current.name, current.priority, platform.clock() - current.started
end

-- sec 秒待つ。レーンの中なら中断を効かせる。レーンの外 (移行前の呼び出し元)
-- からはただの sleep になる。
-- 自分自身が中断された後 (中で runner.start / cancel を呼んだ時) も
-- レーンの中として yield する。drive がそこで再開をやめる
function M.wait(sec)
    if lane_cos[coroutine.running()] then
	coroutine.yield(WAIT, sec)
    else
	if wait_observer ~= nil then
	    wait_observer(sec)
	end
	platform.sleep(sec)
    end
end

-- pred() が真になるまで待つ。真になったら true、timeout 秒過ぎたら false
function M.wait_until(pred, timeout, interval)
    interval = interval or 0.1
    local deadline = platform.clock() + timeout
    while true do
	if pred() then
	    return true
	end
	if platform.clock() >= deadline then
	    return false
	end
	M.wait(interval)
    end
end

return M
