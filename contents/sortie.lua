-- ソーティ
-- zone id:275 - ラ・カザナル宮外郭〔Ｕ１〕
-- zone id:133 - ラ・カザナル宮外郭〔Ｕ２〕
-- zone id:189 - ラ・カザナル宮外郭〔Ｕ３〕

local M = {}

-- mob が探している宝箱などか
function M.mob_found(mob, me)
    local ac_pos = require 'ac/pos'
    -- status は見ない。1 は交戦中の値で、置物の箱には付かないとみられる
    -- (1 を条件にしていた間、ログに一度も found が出なかった)
    if mob.valid_target and mob.is_npc then
	if string.contains(mob.name, "Chest") or
	    string.contains(mob.name, "Casket") or
	    string.contains(mob.name, "Coffer") or
	    string.contains(mob.name, "Diaphanous Bitzer") then
	    if ac_pos.distance(mob, me) < 100 then
		return true
	    end
	end
    end
    return false
end

local noticed = {}  -- 知らせた mob の id。5 秒ごとに同じものを出さない

function M.mob_check(player, me)
    local io_chat = require 'io/chat'
    local mob_arr = windower.ffxi.get_mob_array()
    for i, mob in pairs(mob_arr) do
	if not noticed[mob.id] and M.mob_found(mob, me) then
	    noticed[mob.id] = true
	    io_chat.noticef("#### %s found (%d,%d,%d) status:%s ####",
			    mob.name, mob.x, mob.y, mob.z, tostring(mob.status))
	end
    end
end

local prev_time = os.time()

M.TICK_SOMETHIMES_PERIOD = 5  -- 5秒に1度

function M.tick(player)
    local now = os.time()
    if M.TICK_SOMETHIMES_PERIOD < (now - prev_time) then
	M.tick_sometimes(player)
	prev_time = prev_time + M.TICK_SOMETHIMES_PERIOD
    end
end

-- 近くに Chest / Coffer が出たら、戦闘が終わって落ち着いてから触りに行く。
-- ルートで移動中は、戦闘後に移動を再開する前 (ac/move の wait_battle_over)
local CHEST_RANGE = 25       -- これより遠い Chest は触りに行かない (壁越しを避ける)
local CALM_SEC = 10          -- 誰も敵に殴られていない秒数
local CHEST_RUN_SEC = 15     -- Chest まで走る上限
local CHEST_TOUCH_DIST = 3   -- ここまで近づいてから触る
local CHEST_REACH_DIST = 6   -- 走っても、これより遠ければ触らない
local TOUCH_TRIES = 3        -- 開かない時に押し直す回数の上限
local ACTION_WAIT_SEC = 8    -- 触る前に、詠唱や WS が終わるのを待つ上限
local OPEN_WAIT_SEC = 3      -- 触ってから、開いたと分かるまで待つ上限
local CHEST_POINT_MIN = 100  -- 箱のガリモーフリーはこれ以上 (雑魚は 30 台)
local chest_tried = {}       -- 触りに行った箱の id。1つにつき1回だけ
local touched_names = {}     -- 実際に触った箱の名前

-- 箱の id は次に入った時も同じなので、エリアが変わったら忘れる
windower.register_event('zone change', function()
    chest_tried = {}
    touched_names = {}
    noticed = {}
end)

-- 箱のものとみられるガリモーフリーを最後に得た時刻 (os.clock)。PT の誰が
-- 開けても全員に入るので、箱が開いた印に使う
local chest_point_at = nil
require('incoming/text').add_listener("ガリモーフリーを", function(text)
    local point = tonumber(string.match(text, "ガリモーフリーを(%d+)得た"))
    if point ~= nil and point >= CHEST_POINT_MIN then
	chest_point_at = os.clock()
    end
end)

-- 自分と PT メンバーの誰も、CALM_SEC 秒以内に敵に殴られていない
local function calm(player)
    local role = require 'role'
    local party = windower.ffxi.get_party()
    for i = 0, 5 do
	local member = party and party["p"..i]
	if member ~= nil and member.id ~= nil and role.targeted(member.id, CALM_SEC) then
	    return false
	end
    end
    local pstatus = require 'player_status'
    return player.status == pstatus.IDLE  -- 交戦・イベント中でない
end

local function nearest_chest(me)
    local ac_pos = require 'ac/pos'
    local best, best_d = nil, CHEST_RANGE
    for _, mob in pairs(windower.ffxi.get_mob_array()) do
	if not chest_tried[mob.id] and M.mob_found(mob, me) and
	    (string.contains(mob.name, "Chest") or
	     string.contains(mob.name, "Coffer")) then
	    local d = ac_pos.distance(mob, me)
	    if d < best_d then
		best, best_d = mob, d
	    end
	end
    end
    return best
end

-- pos の dist 以内まで走る。着いたら true。get_pos が nil を返すか、
-- 絡まれるか、移動が止められたら false
local function run_near(get_pos, dist)
    local runner = require 'runner'
    local ac_move = require 'ac/move'
    local ac_pos = require 'ac/pos'
    local deadline = os.time() + CHEST_RUN_SEC
    local arrived = false
    while os.time() < deadline and ac_move.auto and not ac_move.fighting() do
	local me = windower.ffxi.get_mob_by_target("me")
	local pos = get_pos()
	if me == nil or pos == nil then
	    break
	end
	if ac_pos.distance(pos, me) <= dist then
	    arrived = true
	    break
	end
	ac_move.run_to_mob(pos)
	runner.wait(0.2)
    end
    windower.ffxi.run(false)
    return arrived
end

-- 目の前の箱を、開くまで触る。開いたら true。
-- 詠唱中に触っても開かない (2026-12-23 のログ。ファランクスII と重なった) ので、
-- 今の動作が終わるのを待ち、触っている間は次の魔法やアビを送らせない
local function open_chest(chest_mob, name)
    local runner = require 'runner'
    local task = require 'task'
    local ac_move = require 'ac/move'
    local io_chat = require 'io/chat'
    local started = os.clock()
    local status = chest_mob().status
    local function opened()
	local m = chest_mob()
	return m == nil or m.status ~= status or
	    (chest_point_at ~= nil and chest_point_at >= started)
    end
    for i = 1, TOUCH_TRIES do
	task.defer(ACTION_WAIT_SEC + 1)
	runner.wait_until(function() return not task.busy() end, ACTION_WAIT_SEC, 0.2)
	if opened() then
	    return true
	end
	if not ac_move.auto or ac_move.fighting() then
	    return false
	end
	task.hold(OPEN_WAIT_SEC)  -- role/Healer のケアルも止める
	ac_move.action_touch(name)
	runner.wait_until(opened, OPEN_WAIT_SEC, 0.2)
	if opened() then
	    return true
	end
	io_chat.warnf("sortie: %s が開かない (%d/%d)", name, i, TOUCH_TRIES)
    end
    return false
end

-- 箱まで走って触り、元の場所へ戻る。レーンの中で ac_move.auto を true に
-- して呼ぶ (action_touch は auto の間だけ標的を合わせ続ける)
local function touch_chest(chest)
    local runner = require 'runner'
    local ac_move = require 'ac/move'
    local ac_pos = require 'ac/pos'
    local io_chat = require 'io/chat'
    local pstatus = require 'player_status'
    local function chest_mob()
	local m = windower.ffxi.get_mob_by_id(chest.id)
	return m ~= nil and m.valid_target and m or nil
    end
    local me = windower.ffxi.get_mob_by_target("me")
    if me == nil then
	return
    end
    local home = { x = me.x, y = me.y, z = me.z }
    io_chat.noticef("sortie: %s を触りに行く", chest.name)
    run_near(chest_mob, CHEST_TOUCH_DIST)
    if not ac_move.auto or ac_move.fighting() then
	return  -- 絡まれた。chest_tried に入れず、戦闘の後でまた来る
    end
    me = windower.ffxi.get_mob_by_target("me")
    local m = chest_mob()
    if m == nil then
	io_chat.infof("sortie: %s が無くなったので触らない", chest.name)
    elseif me == nil or ac_pos.distance(m, me) > CHEST_REACH_DIST then
	io_chat.warnf("sortie: %s に近づけないので触らない", chest.name)
    else
	if open_chest(chest_mob, chest.name) then
	    io_chat.infof("sortie: %s が開いた", chest.name)
	elseif not ac_move.auto or ac_move.fighting() then
	    return  -- 触る前に絡まれたか止められた。後でまた来る
	end
	touched_names[chest.name] = true
	runner.wait_until(function()
	    local p = windower.ffxi.get_player()
	    return p ~= nil and p.status ~= pstatus.EVENT
	end, CHEST_RUN_SEC, 0.5)
    end
    chest_tried[chest.id] = true
    -- 箱は通路の脇にあることがある。壁に引っかからないよう来た道を戻る
    run_near(function() return home end, 1)
end

-- この名前の箱をもう触ったか。ルートの touch が、開いて消えた箱を
-- 探して移動を打ち切らないために使う
function M.touched(name)
    return touched_names[name] == true
end

-- 近くの箱を全部触る。ルートの移動中に ac/move が呼ぶ
function M.touch_chests()
    local ac_move = require 'ac/move'
    while ac_move.auto and not ac_move.fighting() do
	local me = windower.ffxi.get_mob_by_target("me")
	local chest = me ~= nil and nearest_chest(me) or nil
	if chest == nil then
	    return
	end
	touch_chest(chest)
    end
end

function M.tick_sometimes(player) 
    local me = windower.ffxi.get_mob_by_target("me")
    if me == nil then return end
    M.mob_check(player, me)
    local runner = require 'runner'
    local ac_move = require 'ac/move'
    -- ルートで移動中や、他のジョブが走っている間は割り込まない
    if ac_move.auto or runner.busy() or not calm(player) then
	return
    end
    local chest = nearest_chest(me)
    if chest ~= nil then
	-- 他の処理が体を動かさないよう、中断不可のジョブとして走る
	runner.start("sortie chest", function()
	    ac_move.auto = true
	    touch_chest(chest)
	end, {
	    interruptible = false,
	    on_end = function() ac_move.auto = false end,
	})
    end
end
	
return M
