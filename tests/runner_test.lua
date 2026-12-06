package.path = package.path .. ";../?.lua"
local runner = require('runner')

-- Windower の代わりの、時計を手で進めるスケジューラ
local now = 0
local drivers = {}  -- { co, wake }
local logs = {}

runner.set_platform({
    schedule = function(fn)
	table.insert(drivers, { co = coroutine.create(fn), wake = now })
    end,
    sleep = function(sec) coroutine.yield(sec) end,  -- driver ごと止める
    clock = function() return now end,
    log = function(fmt, ...) table.insert(logs, string.format(fmt, ...)) end,
})

local function run_until(t)
    while true do
	local progressed = false
	for i = #drivers, 1, -1 do
	    local d = drivers[i]
	    if d.wake <= now then
		local ok, sec = coroutine.resume(d.co)
		assert(ok, sec)
		if coroutine.status(d.co) == "dead" then
		    table.remove(drivers, i)
		else
		    d.wake = now + sec
		end
		progressed = true
	    end
	end
	if not progressed then
	    if now >= t then
		return
	    end
	    now = math.min(now + 0.05, t)
	end
    end
end

local function near(a, b)
    return math.abs(a - b) < 1e-6
end

-- 1. wait の通りに進み、終わったらレーンが空く
do
    local steps = {}
    assert(runner.start("basic", function()
	table.insert(steps, now)
	runner.wait(1)
	table.insert(steps, now)
	runner.wait(0.5)
	table.insert(steps, now)
    end))
    assert(runner.busy())
    run_until(now + 2)
    assert(#steps == 3, #steps)
    assert(near(steps[2] - steps[1], 1) and near(steps[3] - steps[2], 0.5))
    assert(not runner.busy())
end

-- 2. 同じ優先度は起動しない。積みもしない
do
    local ran = false
    assert(runner.start("a", function() runner.wait(1) end))
    assert(not runner.start("b", function() ran = true end))
    run_until(now + 2)
    assert(not ran and not runner.busy())
end

-- 3. 強いものが来たら弱いものは次の wait から戻らない
do
    local low_after = false
    local high_done = false
    assert(runner.start("low", function()
	runner.wait(1)
	low_after = true
    end, { priority = runner.PRIORITY_LOW }))
    run_until(now + 0.5)
    assert(runner.start("high", function()
	runner.wait(1)
	high_done = true
    end, { priority = runner.PRIORITY_TOP }))
    assert(runner.current() == "high")
    run_until(now + 2)
    assert(high_done and not low_after)
    assert(not runner.busy())
end

-- 4. interruptible=false は強いものでも止まらず、cancel(true) だけが止める
do
    local reached = 0
    assert(runner.start("ui", function()
	runner.wait(1)
	reached = 1
	runner.wait(1)
	reached = 2
    end, { priority = runner.PRIORITY_LOW, interruptible = false }))
    assert(runner.exclusive())
    assert(not runner.start("x", function() end, { priority = runner.PRIORITY_TOP }))
    assert(not runner.cancel())
    run_until(now + 1.5)
    assert(reached == 1)
    assert(runner.cancel(true))
    run_until(now + 2)
    assert(reached == 1 and not runner.busy())
end

-- 5. エラーは捕まえて知らせ、レーンを空ける
do
    logs = {}
    assert(runner.start("boom", function()
	runner.wait(0.1)
	error("boom")
    end))
    run_until(now + 1)
    assert(not runner.busy())
    assert(#logs == 1 and logs[1]:find("boom", 1, true), logs[1])
end

-- 6. wait_until
do
    local flag = false
    local r1, r2, t1
    assert(runner.start("until", function()
	local t0 = now
	r1 = runner.wait_until(function() return flag end, 3)
	t1 = now - t0
	r2 = runner.wait_until(function() return false end, 0.5)
    end))
    run_until(now + 1)
    flag = true
    run_until(now + 2)
    assert(r1 == true and t1 < 1.2, tostring(t1))
    assert(r2 == false)
end

-- 7. runner.wait 以外の yield は止めて知らせる
do
    logs = {}
    local after = false
    assert(runner.start("raw", function()
	coroutine.yield("sleep", 1)
	after = true
    end))
    run_until(now + 2)
    assert(not after and not runner.busy())
    assert(#logs == 1 and logs[1]:find("想定外", 1, true), logs[1])
end

-- 8. 自分の中で強いものを起動したら、自分は次の wait で止まる
do
    local self_after = false
    assert(runner.start("parent", function()
	runner.start("child", function() end, { priority = runner.PRIORITY_TOP })
	runner.wait(0.1)
	self_after = true
    end, { priority = runner.PRIORITY_LOW }))
    run_until(now + 1)
    assert(not self_after and not runner.busy())
end

-- 9. on_end は終わり方によらず 1 回だけ呼ばれる
do
    local ended = {}
    local function opts(name, priority)
	return { priority = priority,
		 on_end = function() ended[name] = (ended[name] or 0) + 1 end }
    end
    -- 完了
    assert(runner.start("done", function() runner.wait(0.1) end, opts("done")))
    run_until(now + 1)
    -- エラー
    logs = {}
    assert(runner.start("err", function() runner.wait(0.1); error("x") end, opts("err")))
    run_until(now + 1)
    -- cancel。止めた時点で呼ばれ、その後も増えない
    assert(runner.start("cancel", function() runner.wait(1) end, opts("cancel")))
    run_until(now + 0.5)
    assert(runner.cancel())
    assert(ended["cancel"] == 1)
    run_until(now + 2)
    -- 横取り
    assert(runner.start("low", function() runner.wait(1) end,
			opts("low", runner.PRIORITY_LOW)))
    run_until(now + 0.5)
    assert(runner.start("top", function() runner.wait(0.1) end,
			opts("top", runner.PRIORITY_TOP)))
    assert(ended["low"] == 1)
    run_until(now + 2)
    for _, name in ipairs({"done", "err", "cancel", "low", "top"}) do
	assert(ended[name] == 1, name..": "..tostring(ended[name]))
    end
    -- on_end のエラーは知らせるだけで、レーンは空く
    logs = {}
    assert(runner.start("bad_end", function() end,
			{ on_end = function() error("bad") end }))
    run_until(now + 1)
    assert(not runner.busy())
    assert(#logs == 1 and logs[1]:find("後始末", 1, true), logs[1])
end

-- 10. start_wait: 空くまで待って起動する。時間切れなら起動しない
do
    logs = {}
    local order = {}
    assert(runner.start("first", function()
	runner.wait(1)
	table.insert(order, "first")
    end, { interruptible = false }))
    -- レーンの外 (event のハンドラ相当) から呼ぶ。待つのは呼んだ coroutine
    local result = nil
    table.insert(drivers, { wake = now, co = coroutine.create(function()
	result = runner.start_wait("second", function()
	    table.insert(order, "second")
	end)
    end) })
    run_until(now + 3)
    assert(result == true)
    assert(order[1] == "first" and order[2] == "second", table.concat(order, ","))
    -- 時間切れ
    assert(runner.start("long", function() runner.wait(10) end,
			{ interruptible = false }))
    local r2 = nil
    table.insert(drivers, { wake = now, co = coroutine.create(function()
	r2 = runner.start_wait("late", function() end, nil, 1)
    end) })
    run_until(now + 2)
    assert(r2 == false)
    assert(runner.cancel(true))
    run_until(now + 1)
end

-- 11. start_wait をレーンの中から呼ぶと、その場で実行する
do
    local steps = {}
    local ended = false
    assert(runner.start("outer", function()
	table.insert(steps, "outer1")
	assert(runner.start_wait("inner", function()
	    runner.wait(0.5)
	    table.insert(steps, "inner")
	end, { on_end = function() ended = true end }))
	table.insert(steps, "outer2")
    end))
    run_until(now + 2)
    assert(table.concat(steps, ",") == "outer1,inner,outer2", table.concat(steps, ","))
    assert(ended and not runner.busy())
end

-- 12. run_protected: wait を代わりに寝て、エラーでも呼んだ側は死なない
do
    logs = {}
    local steps = {}
    local results = {}
    table.insert(drivers, { wake = now, co = coroutine.create(function()
	results[1] = runner.run_protected("ok", function()
	    table.insert(steps, now)
	    runner.wait(0.5)
	    table.insert(steps, now)
	end)
	local function boom()
	    runner.wait(0.1)
	    error("tick boom")
	end
	results[2] = runner.run_protected("ng", boom)
	-- 同じエラーは 30 秒に 1 回しか出さない
	results[3] = runner.run_protected("ng", boom)
	results[4] = "alive"
    end) })
    run_until(now + 2)
    assert(results[1] == true and results[2] == false and results[3] == false, tostring(results[1])..tostring(results[2])..tostring(results[3]))
    assert(results[4] == "alive")
    -- 偽の時計は 0.05 刻みで進むので、その分の誤差は許す
    assert(math.abs(steps[2] - steps[1] - 0.5) < 0.06, tostring(steps[1])..","..tostring(steps[2]))
    assert(#logs == 1 and logs[1]:find("tick boom", 1, true), #logs)
    assert(not runner.busy())  -- レーンには入らない
end

-- 13. run_protected の中から start_wait しても待てる (tick → 自動ルート)
do
    logs = {}
    local started = nil
    assert(runner.start("busy", function() runner.wait(1) end, { interruptible = false }))
    table.insert(drivers, { wake = now, co = coroutine.create(function()
	runner.run_protected("tick", function()
	    started = runner.start_wait("move", function() end)
	end)
    end) })
    run_until(now + 3)
    assert(started == true, tostring(started))
    for _, l in ipairs(logs) do
	assert(not l:find("想定外", 1, true), l)
    end
end

print("runner_test: ok")
