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

print("runner_test: ok")
