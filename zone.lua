---
--- Zone 毎の情報

local utils = require 'utils'
local ac_pos = require 'ac/pos'
local acitem = require 'item'
local runner = require 'runner'
local res = require 'resources'

local M = {}
__AC = __AC or {}
__AC.zone = M

M.city_zone_id_list = {
    230, 231, 232, 233, -- サンドリア
    234, 235, 236, 237, -- バストゥーク
    238, 239, 240, 241, 242, -- ウィンダス
    243, 244, 245, 246, -- ジュノ
    247, 248, 249, -- ラバオ, マウラ, カザム
    252, -- ノーグ
    256, 257 -- アドゥリン
}

function M.is_city_zone(zone_id)
    if utils.table.contains(M.city_zone_id_list, zone_id) then
	return true
    end
    return false
end

-- 攻略コンテンツのゾーンのうち、is_layered (突入するたびに作られる) でないもの
local content_zone_id_list = {
    37, 38, -- テメナス, アポリオン
    39, 40, 41, 42, 134, 135, 185, 186, 187, 188, -- デュナミス
}
local MOG_GARDEN = 280  -- is_layered だが攻略コンテンツではない

-- ソーティ (ラ・カザナル宮外郭〔Ｕ１〜３〕) などの攻略コンテンツのゾーンか
function M.is_content_zone(zone_id)
    if zone_id == MOG_GARDEN then
	return false
    end
    local zone = res.zones[zone_id]
    return (zone ~= nil and zone.is_layered == true) or
	utils.table.contains(content_zone_id_list, zone_id)
end

function M.in_moghouse(zone_id, pos)
    if pos == nil then
	-- ac_pos.current_pos() はエリアチェンジ中に nil を返す
	return false
    end
    local x = pos.x
    local y = pos.y
    local z = pos.z
    if zone_id == 256 then
	-- x={-6.4, 4.3} y= {-6.2, 9.3}, z=-0.2
	if -7 < x and x < 5 and -7 < y and y < 10 and -1 < z and z < 1 then
	    return true
	end
    elseif zone_id == 257 then
	-- x={-6.2, 4.3}, y={-6.6, 9.3}, z=0
	--if -7 < x and x < 5 and -7 < y and y < 10 and -1 < z and z < 1 then
	if -7 < x and x < 5 and -7 < y and y < 10 then
	    return true
	end
    end
    return false
end

M.zone_table = {
    [2] = require('zone/2_CpntLanding'),    -- ギルド桟橋
    [4] = require('zone/4_BibikiBay'),      -- ビビキー湾
    [6] = require('zone/6_BearclawPn'),     -- 熊爪嶽
    [8] = require('zone/8_BoneyardGl'),     -- 千骸谷
    [7] = require('zone/7_Attohwa'),        -- アットワ地溝
    [9] = require('zone/9_PsoXja'),         -- ソ・ジヤ
    [10] = require('zone/10_ShroudMaw'),    -- 異界の口
    [11] = require('zone/11_OldMoval'),     -- ムバルポロス旧市街
    [12] = require('zone/12_NewMoval'),     -- ムバルポロス新市街
    [13] = require('zone/13_Mine2716'),     -- 2716号採石場
    [15] = require('zone/15_AbysKonscht'),  -- アビセア-コンシュタット
    [24] = require('zone/24_LufaiseMds'),   -- ルフェーゼ野
    [25] = require('zone/25_Misareaux'),    -- ミザレオ海岸
    [26] = require('zone/26_Tavnazia'),     -- タブナジア地下壕
    [32] = require('zone/32_SealionDen'),   -- 海獅子の巣窟
    [33] = require('zone/33_AlTaieu'),      -- アル・タユ
    [34] = require('zone/34_HuXzoi'),       -- フ・ゾイの王宮
    [35] = require('zone/35_RuHmet'),       -- ル・メトの園
    [36] = require('zone/36_EmParadox'),    -- 天象の鎖
    [37] = require('zone/37_Temenos'),      -- テメナス
    [38] = require('zone/38_Apollyon'),     -- アポリオン
    [45] = require('zone/45_AbysTahrongi'), -- アビセア-タロンギ
    [48] = require('zone/48_AlZahbi'),      -- アルザビ
    [50] = require('zone/50_WhiteGate'),    -- アトルガン白門
    [51] = require('zone/51_Wajaom'),       -- ワジャーム樹林
    [52] = require('zone/52_BhafThicket'),  -- バフラウ段丘
    [54] = require('zone/54_ArrpgoReef'),   -- アラパゴ暗礁域
    [57] = require('zone/57_Talacca'),      -- タラッカ入江
    [61] = require('zone/61_Zhayolm'),      -- ゼオルム火山
    [62] = require('zone/62_Halvung'),      -- ハルブーン
    [64] = require('zone/64_Navukgo'),      -- ナバゴ処刑場
    [67] = require('zone/67_JadeSepul'),    -- 翡翠廟
    [68] = require('zone/68_Aydeewa'),      -- エジワ蘿洞
    [70] = require('zone/70_ChocoCirc'),    -- チョコボサーキット
    [78] = require('zone/78_Hazhalm'),      -- ハザルム試験場
    [79] = require('zone/79_Caedarva'),     -- カダーバの浮沼
    [80] = require('zone/80_SSandOria_S'),  -- 南サンドリア〔Ｓ〕
    [82] = require('zone/82_Jugner_S'),     -- ジャグナー森林〔Ｓ〕
    [83] = require('zone/83_Vunkerl_S'),    -- ブンカール〔Ｓ〕
    [84] = require('zone/84_Batallia_S'),   -- バタリア丘陵〔Ｓ〕
    [85] = require('zone/85_LaVaule_S'),    -- ラヴォール村〔Ｓ〕
    [86] = require('zone/86_Everbloom'),    -- 常花の石窟
    [87] = require('zone/87_BasMarket_S'),  -- バストゥーク商業区〔Ｓ〕
    [89] = require('zone/89_Grauberg_S'),   -- グロウベルグ〔Ｓ〕
    [90] = require('zone/90_Pashhow_S'),    -- パシュハウ沼〔Ｓ〕
    [91] = require('zone/91_RolFields_S'),  -- ロランベリー耕地〔Ｓ〕
    [94] = require('zone/94_WinWaters_S'),  -- ウィンダス水の区〔Ｓ〕
    [98] = require('zone/98_SaurChamp_S'),  -- ソロムグ原野〔Ｓ〕
    [100] = require('zone/100_WRonfaure'),  -- 西ロンフォール
    [101] = require('zone/101_ERonfaure'),  -- 東ロンフォール
    [102] = require('zone/102_LaTheine'),   -- ラテーヌ高原
    [103] = require('zone/103_Valkurm'),    -- バルクルム砂丘
    [104] = require('zone/104_Jugner'),     -- ジャグナー森林
    [105] = require('zone/105_Batallia'),   -- バタリア丘陵
    [106] = require('zone/106_NGustaberg'), -- 北グスタベルグ
    [107] = require('zone/107_SGustaberg'), -- 南グスタベルグ
    [108] = require('zone/108_Konschtat'),  -- コンシュタット高地
    [110] = require('zone/110_Rolanberry'), -- ロランベリー耕地
    [111] = require('zone/111_Beaucedine'), -- ボスディン氷河
    [112] = require('zone/112_Xarcabard'),  -- ザルカバード
    [113] = require('zone/113_Teriggan'),   -- テリガン岬
    [114] = require('zone/114_EastAltepa'), -- 東アルテパ砂漠
    [115] = require('zone/115_WSartabarta'), -- 西サルタバルタ
    [116] = require('zone/116_ESartabarta'), -- 東サルタバルタ
    [117] = require('zone/117_Tahrongi'),   -- タロンギ大峡谷
    [118] = require('zone/118_Buburimu'),   -- ブブリム半島
    [121] = require('zone/121_ZiTah'),      -- 聖地ジ・タ
    [122] = require('zone/122_RoMaeve'),    -- ロ・メーヴ
    [124] = require('zone/124_YhoatorJng'), -- ヨアトル大森林
    [125] = require('zone/125_WestAltepa'), -- 西アルテパ砂漠
    [126] = require('zone/126_Qufim'),      -- クフィム島
    [127] = require('zone/127_BehemotDom'), -- ベヒーモスの縄張り
    [128] = require('zone/128_SorrowVall'), -- 慟哭の谷
    [129] = require('zone/129_GhoyusRev'),  -- ゴユの空洞
    [130] = require('zone/130_RuAunGard'), -- ル・オンの庭
    [132] = require('zone/132_AbysLaThein'), -- アビセア-ラテーヌ
    [133] = require('zone/133_OutRaKaz_U2'), -- ラ・カザナル宮外郭〔Ｕ２〕
    [134] = require('zone/134_DynamisBcd'),  -- デュナミス-ボスディン
    [135] = require('zone/135_DynamisXar'),  -- デュナミス-ザルカバード
    [136] = require('zone/136_BeaGlacier_S'), -- ボスディン氷河〔Ｓ〕
    [137] = require('zone/137_Xarcabard_S'), -- ザルカバード〔Ｓ〕
    [138] = require('zone/138_ZvBaileys_S'), -- ズヴァール城外郭〔Ｓ〕
    [139] = require('zone/139_HorlaisPk'),  -- ホルレーの岩峰
    [140] = require('zone/140_GhelsbaOp'),  -- ゲルスバ野営陣
    [142] = require('zone/142_Yughott'),    -- ユグホトの岩屋
    [143] = require('zone/143_Palborough'), -- パルブロ鉱山
    [144] = require('zone/144_Waughroon'),  -- ワールンの祠
    [145] = require('zone/145_Giddeus'),    -- ギデアス
    [146] = require('zone/146_BalgasDais'), -- バルガの舞台
    [147] = require('zone/147_Beadeaux'),   -- ベドー
    [148] = require('zone/148_QulunDome'),  -- クゥルンの大伽藍
    [149] = require('zone/149_Davoi'),      -- ダボイ
    [150] = require('zone/150_MonastiCav'), -- 修道窟
    [151] = require('zone/151_Oztroja'),    -- オズトロヤ城
    [152] = require('zone/152_AltarRoom'),  -- 祭壇の間
    [153] = require('zone/153_Boyahda'),    -- ボヤーダ樹
    [154] = require('zone/154_DragonAery'), -- 龍のねぐら
    [155] = require('zone/155_ZvKeep_S'),   -- ズヴァール城内郭〔Ｓ〕
    [156] = require('zone/156_ThroneRm_S'), -- 王の間〔Ｓ〕
    [159] = require('zone/159_Uggalepih'),  -- ウガレピ寺院
    [160] = require('zone/160_RancorDen'),  -- 怨念洞
    [161] = require('zone/161_ZvahlBails'), -- ズヴァール城外郭
    [162] = require('zone/162_ZvahlKeep'),  -- ズヴァール城内郭
    [163] = require('zone/163_SacriChamb'), -- 生贄の間
    [164] = require('zone/164_Garlaige_S'), -- ガルレージュ要塞〔Ｓ〕
    [165] = require('zone/165_ThroneRoom'), -- 王の間
    [166] = require('zone/166_Ranguemont'), -- ラングモント峠
    [167] = require('zone/167_Bostaunieu'), -- ボストーニュ監獄
    [168] = require('zone/168_OracleChmb'), -- 宣託の間
    [169] = require('zone/169_Toraimarai'), -- トライマライ水路
    [170] = require('zone/170_FullMoonFn'), -- 満月の泉
    [172] = require('zone/172_Zeruhn'),     -- ツェールン鉱山
    [173] = require('zone/173_Korroloka'),  -- コロロカの洞門
    [174] = require('zone/174_Kuftal'),     -- クフタルの洞門
    [175] = require('zone/175_Eldieme_S'),  -- エルディーム古墳〔Ｓ〕
    [176] = require('zone/176_SeaGrotto'),  -- 海蛇の岩窟
    [180] = require('zone/180_Lalloff'),    -- ラ・ロフの劇場
    [182] = require('zone/182_WalkEchoes'), -- ウォークオブエコーズ
    [183] = require('zone/183_Legion'),     -- アブダルスの模型-レギオン
    [184] = require('zone/184_LowDelkfut'), -- デルクフの塔下層
    [189] = require('zone/189_OutRaKaz_U3'), -- ラ・カザナル宮外郭〔Ｕ３〕
    [190] = require('zone/190_RanpsTomb'),  -- 龍王ランペールの墓
    [191] = require('zone/191_Dangruf'),    -- ダングルフの涸れ谷
    [193] = require('zone/193_Ordelles'),   -- オルデール鍾乳洞
    [192] = require('zone/192_InHorutoto'), -- 内ホルトト遺跡
    [194] = require('zone/194_OutHorutot'), -- 外ホルトト遺跡
    [195] = require('zone/195_Eldieme'),    -- エルディーム古墳
    [196] = require('zone/196_Gusgen'),     -- グスゲン鉱山
    [197] = require('zone/197_CrawlNest'),  -- クロウラーの巣
    [198] = require('zone/198_Shakhrami'),  -- シャクラミの地下迷宮
    [200] = require('zone/200_Garlaige'),   -- ガルレージュ要塞
    [201] = require('zone/201_ClstGales'),  -- 突風の回廊
    [202] = require('zone/202_ClstStorms'), -- 雷鳴の回廊
    [203] = require('zone/203_ClstFrost'),  -- 凍結の回廊
    [204] = require('zone/204_FeiYin'),     -- フェ・イン
    [205] = require('zone/205_IfritCldrn'), -- イフリートの釜
    [206] = require('zone/206_QuBiaArena'), -- ク・ビアの闘技場
    [207] = require('zone/207_ClstFlames'), -- 灼熱の回廊
    [208] = require('zone/208_Quicksand'),  -- 流砂洞
    [209] = require('zone/209_ClstTremor'),  -- 震動の回廊
    [211] = require('zone/211_ClstTides'),   -- 海流の回廊
    [212] = require('zone/212_Gustav'),      -- グスタフの洞門
    [215] = require('zone/215_AbysAttohwa'), -- アビセア-アットワ
    [216] = require('zone/216_AbysMisar'),   -- アビセア-ミザレオ
    [217] = require('zone/217_AbysVunkerl'), -- アビセア-ブンカール
    [218] = require('zone/218_AbysAltepa'),  -- アビセア-アルテパ
    [230] = require('zone/230_SSandOria'),  -- 南サンドリア
    [231] = require('zone/231_NSandOria'),  -- 北サンドリア
    [232] = require('zone/232_PSandOria'),  -- サンドリア港
    [233] = require('zone/233_ChatdOrag'),  -- ドラギーユ城
    [234] = require('zone/234_BastokMine'), -- バストゥーク鉱山区
    [235] = require('zone/235_BastokMark'), -- バストゥーク商業区
    [236] = require('zone/236_PortBastok'), -- バストゥーク港
    [237] = require('zone/237_Metalworks'), -- 大工房
    [238] = require('zone/238_WindWaters'), -- ウィンダス水の区
    [239] = require('zone/239_WindWalls'),  -- ウィンダス石の区
    [240] = require('zone/240_PortWind'),   -- ウィンダス港
    [241] = require('zone/241_WindWoods'),  -- ウィンダス森の区
    [242] = require('zone/242_HeavenTowr'), -- 天の塔
    [243] = require('zone/243_RuLudeGard'), -- ル・ルデの庭
    [244] = require('zone/244_UpJeuno'),    -- ジュノ上層
    [245] = require('zone/245_LowJeuno'),   -- ジュノ下層
    [246] = require('zone/246_PortJeuno'),  -- ジュノ港
    [247] = require('zone/247_Rabao'),      -- ラバオ
    [248] = require('zone/248_Selbina'),    -- セルビナ
    [249] = require('zone/249_Mhaura'),     -- マウラ
    [250] = require('zone/250_Kazham'),     -- カザム
    [251] = require('zone/251_HallOfGods'), -- 神々の間
    [252] = require('zone/252_Norg'),       -- ノーグ
    [253] = require('zone/253_AbysUleg'),   -- アビセア-ウルガラン
    [254] = require('zone/254_AbysGraub'),  -- アビセア-グロウベルグ
    [256] = require('zone/256_WestAdoulin'), -- 西アドゥリン
    [257] = require('zone/257_EastAdoulin'), -- 東アドゥリン
    [258] = require('zone/258_Rala'),       -- ララ水道
    [260] = require('zone/260_Yahse'),      -- ヤッセの狩り場
    [261] = require('zone/261_Ceizak'),     -- ケイザック古戦場
    [262] = require('zone/262_Hennetiel'),  -- エヌティエル水林
    [263] = require('zone/263_Yorcia'),     -- ヨルシア森林
    [265] = require('zone/265_Morimar'),    -- モリマー台地
    [266] = require('zone/266_Marjami'),    -- マリアミ渓谷
    [267] = require('zone/267_Kamihr'),     -- カミール山麓
    [268] = require('zone/268_SihGates'),   -- シィの門
    [269] = require('zone/269_MohGates'),   -- モーの門
    [270] = require('zone/270_Cirdas'),     -- シルダス洞窟
    [273] = require('zone/273_WohGates'),   -- ウォーの門
    [272] = require('zone/272_DhoGates'),   -- ドーの門
    [274] = require('zone/274_OutRaKaz'),   -- ラ・カザナル宮外郭
    [275] = require('zone/275_OutRaKaz_U1'), -- ラ・カザナル宮外郭〔Ｕ１〕
    [277] = require('zone/277_RaKazTurris'), -- ラ・カザナル宮天守
    [278] = require('zone/278_GworaCorr'),  -- グォラ-歩廊
    [280] = require('zone/280_MogGarden'),  -- モグガーデン
    [281] = require('zone/281_Leafallia'),  -- リファーリア
    [283] = require('zone/283_SilverKnife'), -- シルバー・ナイフ
    [287] = require('zone/287_LegionB'),    -- アブダルスの模型-レギオンB
    [288] = require('zone/288_EschaZiTah'), -- エスカ-ジ・タ
    [289] = require('zone/289_EschaRuAun'), -- エスカ-ル・オン
    [291] = require('zone/291_ReisenHenge'), -- 醴泉島-秘境
    [292] = require('zone/292_ReisenHenge'), -- 醴泉島-秘境
    [295] = require('zone/295_DynamisBas'), -- デュナミス-バストゥーク
}

for z, m in pairs(M.zone_table) do
    if z ~= m.id then
	print("illegal zone:"..z.." module id:"..m.id)
    end
    -- 各々の zone handler から route_table を参照できるようにする
    m.parent = M
    if m.init ~= nil then
	m.init(M)
    end
end

function M.get_route_table(zone)
    local t = M.zone_table[zone]
    if t ~= nil and t.routes ~= nil then
	return t.routes
    end
    return nil
end

function M.tick(player)
    local zone = windower.ffxi.get_info().zone
    local z = M.zone_table[zone]
    if z ~= nil then
	local tick = z.tick
	if tick ~= nil then
	    tick(player)
	end
    end
end

function M.is_near(zone, name, distance)
    if zone ~= windower.ffxi.get_info().zone then
	return false
    end
    local z = M.zone_table[zone]
    if z ~= nil then
	local points = z.essential_points
	local me = windower.ffxi.get_mob_by_target("me")
	if points ~= nil and me ~= nil then
	    for name2, pos in pairs(points) do
		if name == name2 and ac_pos.distance(me, pos) <= distance then
		    return true
		end
	    end
	end
    end
    return false
end

function M.event_handler(event_type)
    -- print("zone.event_handler:", event_type)
    local zone = windower.ffxi.get_info().zone
    local z = M.zone_table[zone]
    if z ~= nil then
	local handlers = z.event_handlers
	if handlers ~= nil then
	    for i, handler in ipairs(handlers) do
		if handler.event_type == event_type then
		    handler.handler()
		end
	    end
	end
	local items = z.essential_items
	local key_items = z.essential_key_items
	if items ~= nil then
	    acitem.show_own_items(items)
	end
	if key_items ~= nil then
	    acitem.show_own_key_items(key_items)
	end
    end
end

function M.npc_action_handler(zone, mob)
    local zone_obj = M.zone_table[zone]
    if zone_obj ~= nil then
	local handlers = zone_obj.npc_action_handlers
	if handlers ~= nil then
	    for name, handler in pairs(handlers) do
		if mob.name == name then
		    -- contents.npc_action_handler と同じく、レーンの中断不可
		    -- ジョブとして起動して戻る
		    runner.start("npc "..name, function()
			handler(zone, mob)
		    end, {interruptible = false})
		end
	    end
	end
    end
end

return M
