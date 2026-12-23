--- ターゲットの意図
---
--- 「今どこを狙いたいか」をここだけが持つ。<t> をその通りにする手順
--- (0x058 の注入、切り替わったかの確認、掴めない時の復帰) も、ここだけが持つ。
---
--- 分けた理由。注入は「効かない事がある」(タゲロックが残っている等)。
--- 効かないまま /attack を撃つと、その時の <t> (倒した敵の後に隣の味方へ
--- 移ったもの等) を殴りに行き「攻撃対象ではありません」を出し続ける。
--- 対処を呼び出し側に書くと、待機中と戦闘中で同じ手順が二重になる。
---
--- io/net は「注入する」低レベル関数のまま。判断はここに置く。

local M = {}

local control = require 'control'
local runner = require 'runner'
local io_net = require 'io/net'
local io_chat = require 'io/chat'
local keyboard = require 'keyboard'
local command = require 'command'
local task = require 'task'

-- 掴めなかった回数。FAIL_SEC 続いたらタゲを落として掴み直す
local fail_count = 0
local FAIL_SEC = 1

-- FAIL_SEC にあたる回数。1 秒周期で 2 回、0.5 秒周期で 3 回
local function fail_max()
    return math.ceil(FAIL_SEC / control.period) + 1
end

-- 落とす度に書くとログが埋まるので、知らせるのは間引く
local last_warn_time = 0
local WARN_INTERVAL_SEC = 30

-- 注入してから <t> に反映されるまでの待ち
local INJECT_WAIT_SEC = 0.3

local function current_target()
    return windower.ffxi.get_mob_by_target("t")
end

-- 掴めない時の立て直し。<t> が何かを指していればロック残りの疑いが強いので
-- escape で落とす (ロックごと外れる)。<t> が既に無い時は何もしない。
-- 以前はここで tab を押していたが、フォロワーが「ターゲット選択中は
-- 使用できません」を出し続けて棒立ちになっていた。tab をやめたら止まった
local function release(mob, t)
    local now = os.time()
    if now - last_warn_time >= WARN_INTERVAL_SEC then
	last_warn_time = now
	io_chat.warnf("%s を掴めないのでタゲを外す (今の <t>: %s)",
		      tostring(mob.name), t ~= nil and tostring(t.name) or "なし")
    end
    if t ~= nil then
	-- 短押し。呼び出し元の tick 予算を食わないように
	keyboard.longpush_key("escape", 0.05)
    end
    fail_count = 0
end

--- mob を狙う。掴めたら true。
--- 最大 0.3 秒ブロックする (注入の反映待ち)。tick から呼んでよい
function M.want(mob)
    if mob == nil then
	return false
    end
    local t = current_target()
    if t ~= nil and t.index == mob.index then
	fail_count = 0
	return true  -- 既に掴んでいる。入れ直すとタゲが揺れるので触らない
    end
    io_net.target_by_mob(mob)
    runner.wait(INJECT_WAIT_SEC)
    t = current_target()
    if t ~= nil and t.index == mob.index then
	fail_count = 0
	return true
    end
    fail_count = fail_count + 1
    if control.debug then
	local player = windower.ffxi.get_player()
	io_chat.printf("ac/target.want: %s を掴めない (%d/%d) locked:%s valid_target:%s spawn_type:%s <t>:%s",
		       mob.name, fail_count, fail_max(),
		       tostring(player ~= nil and player.target_locked),
		       tostring(mob.valid_target), tostring(mob.spawn_type),
		       t ~= nil and tostring(t.name) or "なし")
    end
    if fail_count >= fail_max() then
	release(mob, t)
    end
    return false
end

--- 狙うのをやめる。次に want した時の為に失敗回数を戻すだけで、
--- <t> は触らない (外すのは release の仕事)
-- 交戦の要求 (/attack) を送った敵と時刻
local ATTACK_RESEND_SEC = 3
local last_attack = { index = nil, t = 0 }

-- 交戦の要求を送る。送ったら true。
-- 同じ敵に ATTACK_RESEND_SEC 秒以内に送っていたら送らない。交戦が成立して
-- status が変わるまで 1 秒以上かかる事があり、毎 tick 送ると「そのコマンドは
-- 実行できない。少し時間をおいてから」で弾かれる (計装で確認)。
-- 詠唱中・WS の構え中 (と完了直後) も送らない (task.busy)。歌い始めや構えの
-- 直後に送って、同じメッセージで弾かれていた (2026-12-07 のログ)
function M.send_attack(c, mob)
    if task.busy() then
	return false
    end
    local now = os.clock()
    if mob ~= nil and last_attack.index == mob.index and
	now - last_attack.t < ATTACK_RESEND_SEC then
	return false
    end
    last_attack = { index = mob ~= nil and mob.index or nil, t = now }
    command.send(c)
    return true
end

-- send_attack が今 mob に送らない (詠唱中か、送って間もなく交戦の成立待ち) か
function M.attack_pending(mob)
    if task.busy() then
	return true
    end
    return mob ~= nil and last_attack.index == mob.index and
	os.clock() - last_attack.t < ATTACK_RESEND_SEC
end

function M.clear()
    fail_count = 0
end

return M
