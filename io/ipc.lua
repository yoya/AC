-- IPC 通信はここ経由で
-- 名前や宛先、コマンドの build/parse もここ。

local M = {}

local control = require 'control'
local runner = require 'runner'
local io_chat = require "io/chat"
local utils = require 'utils'
local split = utils.split
local task = require 'task'
local acitem = require 'item'
local ac_party = require 'ac/party'
local pstatus = require 'player_status'

--[[
    AC.*.Upaupa.WS.1
    sig, target, source, method, arg
]]

local SIGNATURE = "AC"

function M.send(target, method, arg1, arg2, arg3, arg4, arg5)
    local player = windower.ffxi.get_player()
    if control.debug then
	print("io/ipc.send", SIGNATURE, target, player.name, method, arg1)
    end
    local name = "*"
    -- ログイン切り替え時は前のプレイヤー名でメッセージを送る
    if player ~= nil and player.name ~= nil then
	name = player.name
    end
    -- 引数は後ろから順に省略される。途中だけ nil のケースは考えない
    local words = { SIGNATURE, target, name, method }
    for _, arg in ipairs({ arg1, arg2, arg3, arg4, arg5 }) do
	table.insert(words, tostring(arg))
    end
    local command = table.concat(words, ".")
    windower.send_ipc_message(command)
end

function M.send_all(method, arg1, arg2, arg3, arg4, arg5)
    M.send("*", method, arg1, arg2, arg3, arg4, arg5)
end

function M.send_party(method, arg1, arg2, arg3, arg4, arg5)
    -- print("io/ipc.send_party", method, arg)
    local party = windower.ffxi.get_party()
    for _, x in pairs({"p", "a1", "a2"}) do -- アライアンス全員
        for i = 0, 5 do -- 自分含めて全員
            local member = party[x..i]
	    -- 該当メンバーがいる。かつエリア内にいる
            if member ~= nil and member.mob ~= nil then
		local mob = member.mob
		if not mob.is_npc then
		    -- io_chat.print("send_party:", mob.name)
		    M.send(mob.name, method, arg1, arg2, arg3, arg4, arg5)
		    runner.wait(0.2)
		end
            end
        end
    end
    return false
end

-- リーダーが自分の交戦相手をフォロワーへ配る。
--
-- 他 PC の target_index はロックオンしていないと届かないので、こちらから
-- 教える。交戦中 (status ENGAGED) の時だけ配るのは、リーダーがただ見ている
-- だけの敵にフォロワーが飛び付かない為。リーダーの status は /attack on で
-- すぐ立つので、claim が付くのを待つより数秒早い。
local published_index = nil
local published_at = 0
-- 変わらなくても時々送り直す。後から起きた窓やリロードした窓が拾えるように
local PUBLISH_RESEND_SEC = 3

function M.publish_enemy()
    if ac_party.iam_leader() ~= true then
	return
    end
    local player = windower.ffxi.get_player()
    if player == nil then
	return
    end
    local index, id = 0, 0
    if player.status == pstatus.ENGAGED then
	local t = windower.ffxi.get_mob_by_target("t")
	if t ~= nil then
	    index, id = t.index, t.id
	end
    end
    local now = os.time()
    if index == published_index and now - published_at < PUBLISH_RESEND_SEC then
	return
    end
    published_index = index
    published_at = now
    -- send_all は 1 通で済む。send_party は人数分 sleep するので tick では使わない
    M.send_all("enemy", index, id)
end

-- 自分のジョブを他のキャラの AC に知らせる (ac_party.set_member_job)。
-- ジョブが変わった時と、JOB_RESEND_SEC ごと。tick から呼ぶ
local JOB_RESEND_SEC = 60
local published_job = nil
local published_job_at = 0

function M.publish_job()
    local player = windower.ffxi.get_player()
    if player == nil or player.id == nil or player.main_job == nil then
	return
    end
    local job = player.main_job.."/"..tostring(player.sub_job)
    local now = os.time()
    if job == published_job and now - published_job_at < JOB_RESEND_SEC then
	return
    end
    published_job = job
    published_job_at = now
    M.send_all("job", player.id, player.main_job, player.sub_job or "NON")
end

function M.receive(message)
    if control.debug then
	print("io/ipc.receive:", message)
    end
    local sig = message:sub(1, SIGNATURE:len())
    if sig ~= SIGNATURE then
	-- 他のアドオン (WC など) の IPC も全窓に届く。自分宛でないので黙って捨てる
	if control.debug then
	    print("io/ipc.receive: other signature:", sig)
	end
	return
    end
    local words = split(message, ".")
    local target = words[2]
    local source = words[3]
    local method = words[4]
    local arg1 = words[5]
    local arg2 = words[6]
    local arg3 = words[7]
    local arg4 = words[8]
    local arg5 = words[9]
    if control.debug then
	print(target, source, method, arg1)
	if arg1 == nil then
	    io_chat.printf("io/ipc.receive: target:%s source:%s method:%s arg1:nil", target, source, method)
	elseif arg2 == nil then
	    io_chat.printf("io/ipc.receive: target:%s source:%s method:%s arg1:%s", target, source, method, arg1)
	elseif arg3 == nil then
	    io_chat.printf("io/ipc.receive: target:%s source:%s method:%s arg1:%s arg2:%s", target, source, method, arg1, arg2)
	elseif arg4 == nil then
	    io_chat.printf("io/ipc.receive: target:%s source:%s method:%s arg1:%s arg2:%s arg3:%s", target, source, method, arg1, arg2, arg3)
	elseif arg5 == nil then
	    io_chat.printf("io/ipc.receive: target:%s source:%s method:%s arg1:%s arg2:%s arg3:%s arg4:%s", target, source, method, arg1, arg2, arg3, arg4)
	else
	    io_chat.printf("io/ipc.receive: target:%s source:%s method:%s arg1:%s arg2:%s arg3:%s arg4:%s arg5:%s", target, source, method, arg1, arg2, arg3, arg4, arg5)
	end
    end
    local player = windower.ffxi.get_player()
    if target ~= '*' and (player == nil or player.name ~= target) then
	if control.debug then
	    print("io/ipc.receive: not for me")
	end
	return  -- 自分向けじゃない
    end
    if method == 'start' then
	if M.in_party() then
	    M.AC.start()
	else
	    print("not in Party")
	end
    elseif method == 'stop' then
	if M.in_party() then
	    M.AC.stop()
	else
	    print("not in Party")
	end
    elseif method == 'warp' then
	M.receive_warp(source, tonumber(arg1), arg2)
    elseif method == 'all' then
	M.receive_all(arg1, arg2, arg3, arg4, arg5)
    elseif method == 'build' then
	if arg1 == 'party' then
	    if not M.in_party() then
		M.send(source, "submit", "party")
	    end
	else
	    print("ac all build party")
	end
    elseif method == 'enemy' then
	ac_party.set_leader_enemy(source, tonumber(arg1), tonumber(arg2))
    elseif method == 'job' then
	ac_party.set_member_job(tonumber(arg1), source, arg2, arg3)
    elseif method == 'party' then
	M.receive_party(source, arg1, arg2, arg3, arg4, arg5)
    elseif method == 'submit' then
	if arg1 == 'party' then
	    local c = "input /pcmd add "..source
	    -- print("io/ipc.receive_party", c)
	    --  command, delay, period
	    task.set_task_simple(c, 1, 2)
	end
    else
	print("io/ipc.receive: unknown method:"..method)
    end
end

function M.warp_with_ring(arg)
    io_chat.print("指輪ワープ", arg)
    if control.debug then
	print("io/ipc.warp_with_ring", arg)
    end
    task.all_clear()
    local item_name = 'デジョンリング'
    local item_id = 28540
    -- io_chat.info(item_name.."発動 10-12秒前")
    if arg == "holla" then
	item_name = "Ｄ．ホラリング"
	item_id = 26176
    elseif arg == "dim" then
	item_name = "Ｄ．デムリング"
	item_id = 26177
    elseif arg == "mea" then
	item_name = "Ｄ．メアリング"
	item_id = 26178
    end
    io_chat.info(item_name.."10-12秒前")
    -- ac warp と同じく、レーンの中断可ジョブ (優先度 HIGH) にする。
    -- 待っている間も戦闘は止めない
    runner.start_wait("warp ring", function()
	runner.wait(math.random(1,10)/5)
	local slot_right_ring = 14
	acitem.use_equip_item(slot_right_ring, item_id, item_name, 10)
    end, {priority = runner.PRIORITY_HIGH})
end
    
function M.receive_all(arg1, arg2, arg3, arg4, arg5)
    if control.debug then
	print("io/ipc.receive_all", arg1, arg2, arg3, arg4, arg5)
    end
    M.AC.addon_command_handler(arg1, arg2, arg3, arg4, arg5)
end

-- name が自分のパーティのリーダーか。別のエリアにいても分かる
function M.is_my_leader(name)
    local party = windower.ffxi.get_party()
    if party == nil or party.party1_leader == nil then
	return false
    end
    for i = 0, 5 do
	local member = party["p"..i]
	if member ~= nil and member.id == party.party1_leader then
	    return member.name == name
	end
    end
    return false
end

-- リーダーがワープのルートを始めた (ac/move)。同じゾーンにいれば同じルートを
-- 走って、同じギミックで同じ行き先を選ぶ。dests は "," 区切りのルート名
function M.receive_warp(source, zone_id, dests)
    if not M.is_my_leader(source) then
	return
    end
    local zone = windower.ffxi.get_info().zone
    if zone ~= zone_id or dests == nil then
	io_chat.infof("リーダーのワープ: 別のゾーンなので追わない (%s)", tostring(dests))
	return
    end
    local dest_table = {}
    for d in dests:gmatch("[^,]+") do
	table.insert(dest_table, d)
    end
    io_chat.infof("リーダーのワープを追う: %s", dests)
    local aczone = require 'zone'
    local ac_move = require 'ac/move'
    ac_move.auto_move_to(zone, dest_table, aczone.get_route_table(zone))
end

function M.in_party()
    local party = windower.ffxi.get_party()
    if party.party1_leader == nil then
	return false -- パーティに入っていない
    end
    return true -- パーティに入ってる
end

function M.receive_party(source, arg1, arg2, arg3, arg4)
    if control.debug then
	io_chat.print("io/ipc.receive_party", arg1, arg2, arg3, arg4)
    end
    if arg1 == "build" then
	if not M.in_party() then
	    M.send(source, "party", "submit")
	end
    elseif arg1 == "submit" then
	local c = "input /pcmd add "..source
	-- print("io/ipc.receive_party", c)
	--  command, delay, period
	task.set_task_simple(c, 1, 2)
    else
	if M.in_party() then
	    M.AC.addon_command_handler(arg1, arg2, arg3, arg4)
	end
    end
end

return M
