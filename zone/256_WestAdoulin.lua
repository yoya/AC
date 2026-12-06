-- 西アドゥリン

local M = { id = 256 }

local acitem = require 'item'
local utils = require 'utils'
local io_net = require 'io/net'
local ac_equip = require 'ac/equip'

M.orig_body_item_id = 0
function M.zone_in()
    local orig_item_id = ac_equip.equip_item_by_slot_name("body")
    if orig_item_id ~= nil and orig_item_id ~= 27923 then
	M.orig_body_item_id = orig_item_id
    else
	-- 既にガーブを着ている等で元が判らない。前の記録は当てにならないので
	-- (キャラを切り替えると前のキャラのものが残る) 戻さない
	M.orig_body_item_id = 0
    end
    ac_equip.equip_item("body", 27923)  -- カウンセラーガーブ
end

function M.zone_out()
    local contents = require 'contents'
    contents.clear_zone_override()
    if  M.orig_body_item_id > 0 then
	ac_equip.equip_item("body", M.orig_body_item_id) -- 前のに戻す
	M.orig_body_item_id = 0
    end
end

M.routes = {
    -- ハウス内
    moogle = {  -- 開始地点が他にマッチしないように
	{x=0, y=0, z=0,desc="ハウス内"}, {x=0, y=0, z=0},
    },
    logout = {
	{x=0, y=0, z=0,desc="ログアウト"}, {command="ac logout"},
    },
    -- PIO
    pio = { {x=-105.5,y=-13.5,desc="PIO(Task Delegator)"}, {x=-101,y=-11},
	{x=-96.2,y=15.5}, -- {x=-88.8,y=15}
	{x=-89.3,y=16.2,z=3.3}, {target="Task Delegator"}, {a="touch"}
    },
    levil = { {x=-105.5,y=-13.5,desc="PIO(Levil)"}, {x=-101,y=-11},
	{x=-97,y=16}, {x=-88.4,y=13}, {a="f8touch"}
    },
    piowp =  {{x=-88.8,y=15,desc="PIOからワープ"},  {x=-96.2,y=15.5},
	{x=-102.4,y=-11.13}, {x=-107.3,y=-11.1,a="f8touch"}, 
    },
    -- COU
    cou = { {x=4.9,y=-4.7,z=0,desc="COU"}, {x=-10,y=6,z=-0.1}, {x=-32.5,y=28.7,z=0.7},
	{x=-31.8,y=30}, {x=-29.1,y=35.1},
	{x=-28.6,y=35.8} ,{a="f8touch"}
    },
    ['cou-works'] = {
	{x=4.9,y=-4.7,z=0,desc="COUワークス受注"}, {x=-10,y=6,z=-0.1}, {x=-32.5,y=28.7,z=0.7},
	{x=-31.8,y=30}, {x=-29.1,y=35.1},
	{x=-28.6,y=35.8}, {a="f8touch"}, {target="Task Delegator"},
	{wait=2}, {keys={"enter", "enter", "enter"}}, {wait=2},
	{a="f8touch"}, {target="Task Delegator"}, {wait=2},
	{keys={"enter"}}, {wait=1},
	{keys={"down", "down", "enter"}}, {wait=1},
	{keys={"enter"}}, {wait=1},
	{keys={"down", "down", "enter"}}, {wait=1},
	{keys={"up", "enter"}}, {wait=1}, {a="esc"},
	{command="ac warp"}
    },
    couwp = { {x=-30,y=33.7,desc="COUからワープ"}, {x=-32.5,y=28.7,z=0.7}, {x=-10,y=6,z=-0.1},
	{x=1.3,y=-2.4}, {x=0.9,y=-2.3}, -- {x=2.0,y=-2.9},
	{x=4,y=-4.5,z=0}, {a="f8touch"}
    },
    -- MUM
    mum = {
	{x=-21.9,y=-81.9,z=-0.2,desc="MUM"}, {x=-15.7,y=-89.6},
	{x=-16,y=-92.9}, {x=-32.7,y=-110.3}, {x=-37.8,y=-108},
	{x=-39.8,y=-106.5}
	-- {x=-39.8,y=-106.5,a="f8touch"}
    },
    mumwp = {
	{x=-39.8,y=-106.5,desc="MUMからワープ"},{x=-37.8,y=-108},
	{x=-32.7,y=-110.3}, {x=-16,y=-92.9},
	{x=-15.7,y=-89.6}, {x=-21.9,y=-81.9,z=-0.2},
	{a="f8touch"}
    },
    -- INV
    inv = {
	{x=91.5,y=-49,z=-0.2,desc="INV"}, {x=90,y=-52}, {x=90,y=-56},
	{x=104,y=-75}, {x=104,y=-79}, {x=100.7,y=-83.4,z=-0.7},
	{a="f8touch"}
    },
    invwp = {
	{x=100.7,y=-83.4,z=-0.7,desc="INVからワープ"}, {x=104,y=-79},{x=104,y=-75},
	{x=90,y=-56}, {x=90,y=-52},{x=91.5,y=-49,z=-0.2},
	{a="f8touch"}
    },
    -- WP レンタルハウス
    tomato = { -- レンタルハウスから水道トマトの場所
	{x=-1.4,y=-142,desc="レンタルハウスから水道トマトの場所"}, {x=11.1,y=-137.8}, {x=37.3,y=-158},
	{x=77.21,y=-181.4}, {x=81,y=-180.1}, {x=81.7,y=-151.4},
	{x=80.6,y=-148.7}, {x=78.9,y=-148.5}, {}
    },
    -- F5から
    f5rala = { -- F5からララ水道
	{x=51,y=126.3,desc="F5からララ水道"}, {x=29.8,y=102.7}, {x=-41.3,y=102.8},
	{x=-43,y=121}, {x=-75,y=121.5}, {x=-74.6,y=118.9}, {}
    },
    -- ビッグブリッジ前
    k8rala = {
	{x=174.8,y=-35.8,z=3.8,desc="ビッグブリッジ前からララ水道"}, {x=141.4,y=-2.3,z=4},
	{x=141.9,y=37.2,z=12}, {x=145.4,y=37.1,z=12},
	{x=145.1,y=4.8,z=20}, {x=142,y=4.4,z=20}, {}
    },
    -- Defliaa から
    def2nuna = {--  Nunaarl(子ミスラ)へ
	{x=41,y=-117,z=2,d=1,desc="DefliaaからNunaarl(子ミスラ)"}, {x=32,y=-121,z=0,d=1},
	{x=24,y=-121,d=1}, --{x=15,y=-112,z=-0.1,d=1},
	{x=15,y=-112,z=0,d=1}, {a="f8"},
	{target="Nunaarl Bthtrogg"}, {show="bag_empty_epace"},
	{a="touch"}
    },
    def2mog = { -- モグハウスへ
	{x=41,y=-117,z=2,desc="Defliaaからモグハウス"}, {x=32,y=-121,z=0,d=1},
	{x=5,y=-133}, {x=0,y=-137}, {}
    },
    -- HP2から
    hp2unity = {  -- 子ミスラ
	{x=31,y=-163,z=0,desc="HP2からユニティ(子ミスラ)"}, {x=23,y=-151}, {x=18,y=-113},
	{x=15.2,y=-111.3,z=-0.1}, {a="f8"},
	{touch="Nunaarl Bthtrogg"},
    },
    def2emi = {  -- エミネンスのガルカ
	{x=42,y=-117,z=2,desc="Defliaaからエミネンスのガルカ"}, {x=33,y=-121}, {x=16,y=-122,d=1}, {a="f8"},
	{target="Eternal Flame"}, {auto=true},
	{wait=2}, {target_lockon=false}  -- タゲロックは外す
    },
    -- モグハウスから出たとこ
    eminence = {  -- エミネンスのガルカ
	{x=7.7,y=-147.1,z=0.7,desc="エミネンスのガルカ"}, {x=5,y=-141},
	{x=12,y=-123,d=1}, {target="Eternal Flame"}, {auto=true},
	{wait=2}, {target_lockon=false}  -- タゲロックは外す
    },
    mog2unity = {  -- ミスラ
	{x=7.7,y=-147.1,z=0.7,desc="モグハウスからユニティ(ミスラ)"}, {x=15,y=-120},
	{x=14,y=-112,z=-0.1}, {touch="Nunaarl Bthtrogg"}
    },
}

M.essential_points = {
    moogle = {x=0, y=0, z=0}, -- モグハウス内のモーグル
    wp_pio = {x=-110.5,y=-13.5,z=4},
    wp_mum = {x=-21,y=-79.9,z=-0.2},
    wp_cou = {x=4.9,y=-4.8,z=0},
    wp_inv = {x=91.5,y=-49,z=-0.2},
    hp_2_M = {x=31,y=-163,z=0},
    -- x=(-2.3, 7.7), y=(-147.1, -141.2), z={-0.7,0.7}
    moghouse = {x=2.7,y=-144.3,z=-0.7,dx=6,dy=4},
}

M.automatic_routes = {
    moogle = {
	{ route="moogle" }, -- 動かないように
	{ route="logout", contents="Redeem"},
    },
    wp_pio = { route="pio"},
    wp_mum = { route="mum" },
    wp_cou = {
	{ route="cou" },
	{ route="cou-works", contents="works" },
    },
    wp_inv = { route="inv" },
    hp_2_M = { route="hp2unity" },
    moghouse = {
	{ route="eminence", contents="Redeem" }, -- エミネンスのガルカ
	--{ route="mog2unity", contents="UnityWanted" }, -- 子ミスラ
	--{ route="mog2unity", contents="Peculiar" }, -- 子ミスラ
	{ route="mog2unity" },
    },
}

local sell_items = {
    -- 4101, -- 水のクリスタル 売らない可能性あるので
    5945, -- プライズパウダー
    12305, -- アイスシールド
    12385, -- アケロンシールド
    12387, -- ケーニヒシールド
    --
    3520, -- 炎将の赤石
    3521, -- 女王の透石
    3522, -- 鳥王の翠石
    3523, -- 巨人の黄石
    3524, -- 隠者の紫石
    3525, -- 海蛇の藍石
    3526, -- 七色の白石
    3527, -- 星月の黒石
    --
    1155, -- 砂鉄
    17296, -- 石つぶて
}

local sell_item_id_set = utils.table.convert_array_to_set(sell_items)

local selljunk_running = false

function M.tick(player)
    local ac_move = require 'ac/move'
    if acitem.inventory_has_item_in_set(sell_item_id_set) then
	local mob = windower.ffxi.get_mob_by_name("Defliaa")
	local me = windower.ffxi.get_mob_by_target("me")
	if mob ~= nil and me ~= nil and me.x > 25.5 then
	    if mob.distance < 30 then
		io_net.target_by_mob_id(mob.id)
		windower.ffxi.run(false)
		-- 売却はレーンで起動して戻る。起動できた時だけ「ここでは売った」
		-- 印を付ける。移動中などで起動できなければ次の tick でやり直す
		if not selljunk_running and
		    M.parent.AC.idle_function_sell_junk_items(mob) then
		    selljunk_running = true
		end
	    else
		selljunk_running = false
		if mob.distance < 700 then
		    ac_move.run_to_mob(mob)
		end
	    end
	end
    else
	selljunk_running = false
    end
end

return M
