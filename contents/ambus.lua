local M = {}
-- このファイルの中だけで使う関数。定義 (function 名前) より前で使う所が
-- あるので、先に local で宣言しておく (グローバルにしない)
local search_enemy, search_prefer_enemy

local command = require 'command'
local io_net = require 'io/net'
local io_chat = require 'io/chat'

local ac_party = require 'ac/party'
local iam_leader = ac_party.iam_leader

local acmob = require 'mob'
local keyboard = require 'keyboard'
local pstatus = require 'player_status'
local push_keys = keyboard.push_keys

-- これらの敵と戦っていて、それ以外の敵が現れた時は、
-- それ以外の方にターゲットを移す

local postpone_enemies = { -- ボス。後回し
    ["Bozzetto Enceladus"] = true, -- 巨人族
    ["Dastardly Banneret"] = true, -- アルカナ類 イヴィルウェポン
    ["Bozzetto Necronura"] = true, -- ボロッゴ族(かえる)
    ["Possessed Heartwing"] = true, -- リフキン
    ["Master Manipulator"] = true, -- ソウルフレア
    ["Goes"] = true, -- プリン
    ["Splendid Sakura"] = true, -- プラントイド
}

local prefer_enemy_table = { -- 先に倒すべき敵
    -- 巨人族
    "Bozzetto Marshal",      -- 戦士   (マイティストライク)
    "Bozzetto Swiftshooter", -- 狩人   (イーグルアイ)
    "Bozzetto Fistfighter",  -- モンク (百烈拳)
    "Bozzetto Trainer",      -- 獣使い (あやつる)
    -- アルカナ類 イヴィルウェポン
    "Iniquitous Axes",
    "Iniquitous Staves",
    "Iniquitous Blades",
    "Iniquitous Scythes",
    "Iniquitous Cudgels",
    "Iniquitous Spears",
    "Iniquitous Katana",
    "Bozzetto Golden Bomb",
    -- ボロッゴ族(かえる)
    "Bozzetto Croaker",
    -- ハートウィンド
    "Tenacious Umbril",  -- アンブリルははやく倒す
    "Shifty Umbril",
    "Brawny Umbril",
    "Resilient Umbril",
    "Tireless Umbril",
    -- "Alacritous Leafkin", -- リフキンは残した方が良い
    -- "Vital Leafkin",
    -- "Keen Leafkin",
    -- "Eldritch Leafkin",
    -- "Rejuvenating Leafkin",
    -- ソウルフレア
    "Bozzetto Imp",
    -- プラントイド
    "Hibernating Hickory",
    "Languishing Larch",
}

function search_prefer_enemy()
    local arr = {}
    for i, name in ipairs(prefer_enemy_table) do
	local mob = windower.ffxi.get_mob_by_name(name)
	if mob ~= nil then
	    -- io_chat.print("search_prefer_enemy", mob.name, mob.status)
	    if  mob.status == pstatus.IDLE or mob.status == pstatus.ENGAGED then
		table.insert(arr, mob)
	    end
	end
    end
    return arr
end

function search_enemy(range, excludeEmemy)
    -- print("search_enemy", range, excludeEmemy)
    -- 何故かアンバスでは常に空っぽが返る
    -- local mob_arr = windower.ffxi.get_mob_array()
    local mob_arr = search_prefer_enemy()
    -- io_chat.print("search_enemy: #mob_arr", #mob_arr)
    for i, mob in ipairs(mob_arr) do
	io_chat.set_next_color(8) -- 明るい赤紫
	io_chat.print("search_enemy name", excludeEmemy, mob.name)
	-- is_mob_attackable ではなく is_enemy。claim は見ない
	if acmob.is_enemy(mob) and mob.distance < range then
	    if mob.name ~= excludeEmemy then
		return mob
	    end
	end
    end
end

function M.tick(player)
    if player.status == pstatus.ENGAGED then
	local mob = windower.ffxi.get_mob_by_target("t")
	if mob == nil then
	    return
	end
	--[[
	if iam_leader() == false then
	    local p1 = windower.ffxi.get_mob_by_target("p1")
	    if p1.target_index ~= mob.index then
		io_chat.set_next_color(8) -- 明るい赤紫
		io_chat.print("敵が違うので戦闘中断")
		command.send('input /attackoff <me>')
	    end
	    end
	]]
	if postpone_enemies[mob.name] == true then
	    -- print("postpone_enemies")
	    local next_mob = search_enemy(30, mob.name)
	    if next_mob ~= nil then
		io_chat.set_next_color(8) -- 明るい赤紫
		io_chat.print("より優先度の高い敵を発見")
		command.send('input /attackoff <me>')
		io_net.target_by_mob(next_mob)
		command.send('wait 1; input /attack <t>')
	    end
	end
	-- 敵から距離があると近づく処理。飛ばされた後用
	if 5 < mob.distance then
            push_keys({"w", "w", "w"})
	end
    end
end

return M
