-- モグガーデン

local M = {}

local utils = require 'utils'
local runner = require 'runner'
local split_multi = utils.string.split_multi

local command = require 'command'
local control = require 'control'
local keyboard = require 'keyboard'
local push_keys = keyboard.push_keys

local io_chat = require 'io/chat'
local io_net = require 'io/net'

local acitem = require 'item'

local item_data = require 'item/data'
local crystal_ids = item_data.crystal_ids -- クリスタル/塊

function M.tick(player)
    if not control.auto then return end
    local mob = windower.ffxi.get_mob_by_target("t")
    if mob == nil then
---        print("no target")
        return
    end
    if mob.name == "Green Thumb Moogle" then
	M.parent.AC.idle_function_sell_junk_items(mob)
    elseif mob.name == "Ephemeral Moogle" then
        -- メニュー操作で長く待つので、レーンの中断不可ジョブにして戻る
        runner.start("garden crystal", function()
	    if acitem.check_inventory_freespace() then
		for i, id in pairs(crystal_ids) do
		    if acitem.bags_has_item(id) then
			acitem.bags_to_inventory(id)
			runner.wait(1)
		    end
		end
	    end
	    for i, id in pairs(crystal_ids) do
		if acitem.inventory_has_item(id) then
		    acitem.trade_by_item_id(mob, id)
		    runner.wait(3)
		    io_net.target_by_mob(mob)
		end
	    end
	    runner.wait(7)
	    io_net.target_by_mob(mob)
        end, {interruptible = false})
    elseif mob.name == "Garden Furrow" or mob.name == "Garden Furrow #2"
           or mob.name == "Garden Furrow #3" then
        local id = 940 -- 反魂樹の根
        acitem.trade_by_item_id(mob, id)
        control.auto = false
    elseif string.find(mob.name, "Mineral Vein") or
	string.find(mob.name, "Arboreal Grove") then
        runner.start("garden gather", function()
	    while control.auto do
		push_keys({"escape", "f8", "enter"})
		runner.wait(2)
		push_keys({"enter"})
		runner.wait(3)
		if acitem.diff_inventory_total_num() == 0 or
		    acitem.check_inventory_freespace() == false then
		    control.auto = false
		end
	    end
        end, {interruptible = false})
    elseif mob.name == "Pond Dredger" then
        runner.start("garden pond", function()
	    control.auto = false
	    runner.wait(2)
	    push_keys({"escape", "f8", "enter"})
	    runner.wait(3)
	    push_keys({"enter"})
        end, {interruptible = false})
    end
end

-- 同じメッセージで複数 incoming handler が動く事があるので、その対処
local furrow_check = false  -- 畑
local pond_check = false  -- 池
local rearing_check = false  -- モンスター飼育

M.furrow_count   = -1  -- 畑
M.arboreal_count = -1  -- 木立
M.mineral_count  = -1  -- 鉱脈
M.pond_count     = -1  -- 池
M.coast_count    = -1  -- 海
M.rearing_count  = -1  -- お世話
--
M.furrow_rank   = -1  -- 畑
M.arboreal_rank = -1  -- 木立
M.mineral_rank  = -1  -- 鉱脈
M.pond_rank     = -1  -- 池
M.coast_rank    = -1  -- 海
M.rearing_rank  = -1  -- お世話

M.rankup_count_table = {
    furrow   = { 0,  3, 10, 46, 127, 256, 512, 99999 },  -- 畑
    arboreal = { 0 , 9, 20, 74, 195, 300, 750, 99999 },  -- 木立
    mineral  = { 0,  9, 20, 74, 196, 300, 750, 99999 },  -- 鉱脈
    pond     = { 0,  3,  7, 16,  29,  50,  80, 99999 },  -- 池
    coast    = { 0,  3,  7, 16,  29,  50,  80, 99999 },  -- 海
    rearing  = { 0, 15, 20, 40,  60,  80, 100, 99999 },  -- お世話
}

-- M.check_garden_rankup("海", ”coast”)
function M.check_garden_rankup(name, label)
    local count = M[label..'_count']
    local rank = M[label..'_rank']
    local rankup_table = M.rankup_count_table[label]
    if count >= 0 and rank >= 0 then
	if rankup_table[rank+1] <= count then
	    io_chat.noticef("%sランクアップ(%d => %d), need:%d <= count:%d",
			    name,  rank, rank + 1, rankup_table[rank+1], count)
	end
    end
end

--[[
function M.check_coast_rankup()
    if M.coast_count >= 0 and M.coast_rank >= 0 then
	io_chat.printf("海 rank:%d => %d???, count:%d <= %d",
		       M.coast_rank, M.coast_rank + 1,
		       M.rankup_count_table.coast[M.coast_rank],
		       M.coast_count
	)
	if M.rankup_count_table.coast[M.coast_rank] <= M.coast_count then
	    io_chat.printf("海ランクアップ rank:%d => %d, count:%d <= %d",
			   M.coast_rank, M.coast_rank + 1,
			   M.rankup_count_table.coast[M.coast_rank],
			   M.coast_count
	    )
	end
    end
end
]]

function M.incoming_text_handler(text)
    local mob = windower.ffxi.get_mob_by_target("t")
    if string.contains(text, "の記録を") then
	furrow_check = true
	pond_check = true
	rearing_check = true
    end
    if M.furrow_rank < 0 and string.contains(text, "モーグリの畑") then
	local s = split_multi(text, {"ランク"})
	M.furrow_rank = utils.tonumber(s[2])
	io_chat.info("畑(furrow_rank)", M.furrow_rank)
	M.check_garden_rankup("畑", "furrow")
    end
    if M.arboreal_rank < 0 and string.contains(text, "よく手入れされた木立") then
	local s = split_multi(text, {"ランク"})
	M.arboreal_rank = utils.tonumber(s[2])
	io_chat.info("木立(arboreal_rank)", M.arboreal_rank)
	M.check_garden_rankup("木立", "arboreal")
    end
    if M.coast_rank < 0 and string.contains(text, "海岸に仕掛けられた網") then
	local s = split_multi(text, {"ランク"})
	M.coast_rank = utils.tonumber(s[2])
	io_chat.info("海(coast_rank)", M.coast_rank)
	M.check_garden_rankup("海", "coast")
    end
    if M.pond_rank < 0 and string.contains(text, "淡水の池に仕掛けられた網") then
	local s = split_multi(text, {"ランク"})
	M.pond_rank = utils.tonumber(s[2])
	io_chat.info("池(pond_rank)", M.pond_rank)
	M.check_garden_rankup("淡水の池", "pond")
    end
    if M.mineral_rank < 0 and string.contains(text, "露出した鉱脈") then
	local s = split_multi(text, {"ランク"})
	M.mineral_rank = utils.tonumber(s[2])
	io_chat.info("鉱脈(mineral_rank)", M.mineral_rank)
	M.check_garden_rankup("鉱脈", "mineral")
    end
    -- 
    if furrow_check and	string.contains(text, "畑での収穫回数：") then
	local s = split_multi(text, {"畑での収穫回数：", "木立の収穫回数：", "鉱脈の収穫回数："})
	M.furrow_count = utils.tonumber(s[2])
	M.arboreal_count = utils.tonumber(s[3])
	M.mineral_count = utils.tonumber(s[4])
	io_chat.set_next_color(7)
	io_chat.print("furrow_count ", M.furrow_count,
		      "arboreal_count", M.arboreal_count,
		      "mineral_count", M.mineral_count)
	furrow_check = false
    end
    if pond_check and string.contains(text, "池での漁獲回数：") then
	local s = split_multi(text, {"池での漁獲回数：", "海での漁獲回数："})
	M.pond_count = utils.tonumber(s[2])
	M.coast_count = utils.tonumber(s[3])
	io_chat.set_next_color(7)
	io_chat.print("pond_count", M.pond_count,
		      "coast_count", M.coast_count)
	pond_check = false
	M.check_garden_rankup("淡水の池", "pond")
	M.check_garden_rankup("海", "coast")
    end
    if rearing_check and text:contains( "モンスター飼育完了総数：") then
	local s = split_multi(text, {"お世話した回数：", "モンスター飼育完了総数："})
	M.rearing_count = utils.tonumber(s[2])
	io_chat.set_next_color(7)
	io_chat.print("rearing_count", M.rearing_count)
	rearing_check = false
    end
    if text:contains( "all売却 end") then
	local item_ids = acitem.data.crystal_ids
	if acitem.inventory_count_by_item_ids(item_ids) > 0 then
	    command.send("ac move ephe")
	else
	    local player = windower.ffxi.get_player()
	    if player.target_locked then
		io_chat.info("移動", M.mineral_rank)
		windower.ffxi.run(true)
	    end
	end
	-- local flotsam = windower.ffxi.get_mob_by_name("Flotsam")
	-- 消えても情報に変化なしなので困る
    end
    --
    -- モグに戻る処理
    --
    if mob ~= nil and mob.name == 'Flotsam' then
	    if text:contains("を手にいれた！") or text:contains("を処分しました") then
		command.send("ac move mogsale")
	    end
    end
    if text:contains("今はここまでにしておいた方がよさそうだ") or
	text:contains("アイテムを整理した後、話しかけてください") then
	command.send("ac move mogsale")
    end
end

return M
