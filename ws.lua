-- weapon skill

require('functions')
local res_name = require 'res_name'
local utils = require 'utils'
local command = require 'command'
local io_chat = require 'io/chat'
local control = require 'control'
local res = require 'resources'

local M = {}

M.weaponskill = 'flat'

-- 敵の半径 (model_size) にこれを足した距離まで近づいていれば WS を撃つ。
-- 以前は 5。それでも遠くて WS が無効になり TP だけ減るのが確認された
local WS_RANGE_MARGIN = 3.5
-- 弓・銃の WS は遠くから撃てる。距離はゲームの射程 (25 前後) より短め
local RANGED_WS_MARGIN = 20
-- 値は要る武器のスキル (res/skills.lua)。25:弓術 26:射撃
local ranged_ws_keys = { apex = 25, leaden = 26, hot = 26, wild = 26 }
-- 遠隔武器 (range_type) ごとに撃てる矢弾 (ammo_type)
local AMMO_FOR_RANGE = {
    Bow = "Arrow", Crossbow = "Bolt", Gun = "Bullet", Cannon = "Shell",
}

-- slot ("range" / "ammo") に装備中の物の res。無ければ nil
local function equipped_item(slot)
    local equipment = windower.ffxi.get_items().equipment
    local index = equipment[slot]
    if index == nil or index == 0 then
	return nil
    end
    local item = windower.ffxi.get_items(equipment[slot.."_bag"], index)
    return type(item) == "table" and res.items[item.id] or nil
end

-- その WS を今の装備で撃てるか。遠隔 WS は、合う遠隔武器と矢弾が要る。
-- get_abilities には、装備が合わなくても遠隔 WS が載ることがある
-- (「適切な武器を装備していないので遠隔攻撃できない」になる)。
-- 銀銭など、撃てない物も ammo に入るので種類まで見る
local function weapon_ready(key)
    local skill = ranged_ws_keys[key]
    if skill == nil then
	return true  -- 近接の WS
    end
    local range, ammo = equipped_item("range"), equipped_item("ammo")
    return range ~= nil and ammo ~= nil and range.skill == skill and
	ammo.ammo_type ~= nil and ammo.ammo_type == AMMO_FOR_RANGE[range.range_type]
end

local prefer_weapon_skill = {
    'dragon', 'victory', 'asyura', 'shishin', 'tokon', 'rangeki', 'combo', -- 格闘
    'rudra', 'evis', 'manda', 'exen',  'dance', 'shadow', -- 短剣
    'savage', 'chant', 'requ', 'vorpal', -- 'circle', -- 片手剣
    'reso','ground', -- 両手剣
    'rui', 'ramp', 'deci', 'raging', -- 片手斧
    'ukko', 'steel', 'uph', 'shield', --両手斧
    'cam', 'dai', 'impulse', 'penta',  -- 両手槍
    'demi', 'spin', 'frost', -- 両手剣
    'kuu', 'jin', 'ten', 'shun', 'rin', -- 片手刀
    'fudo', 'gekko', 'kasha', 'shoha', 'hocho', 'kagero', 'yuki', 'enpi',-- 両手刀
    'moon', 'realm', 'hexa', 'shine', -- 片手棍
    'myrkr', 'spirit', 'full', 'heavy', -- 両手棍
    'spiral', 'cross', 'ent', -- 両手鎌
    'apex', -- 弓
    'leaden', 'hot', 'wild' -- 射撃(銃)
}

M.weaponskill_table = {
    -- 格闘
    -- tackle = 'タックル',
    combo = 'コンボ',
    rangeki = '乱撃',
    shishin = '四神円舞',
    victory = 'ビクトリースマイト',
    tokon = '闘魂旋風脚',
    dragon = 'ドラゴンブロウ',
    asyura = '夢想阿修羅拳',
    -- 短剣
    evis = 'エヴィサレーション',
    manda = 'マンダリクスタッブ',
    rudra = 'ルドラストーム',
    dance = 'ダンシングエッジ',
    shadow = 'シャドーステッチ',
    wasp = 'ワスプスティング',
    energy = 'エナジードレイン',
    aeolian = 'イオリアンエッジ',
    exen = 'エクゼンテレター',
    -- 片手剣
    requ = 'レクイエスカット',
    savage = 'サベッジブレード',
    chant = 'シャンデュシニュ',
    vorpal = 'ボーパルブレード',
    flat = 'フラットブレード',
    circle = 'サークルブレード',
    -- 両手剣
    demi = 'デミディエーション',
    spin = 'スピンスラッシュ',    
    reso = 'レゾルーション',
    ground = 'グラウンドストライク',
    frost = 'フロストバイト',
    -- 片手斧
    rui = 'ルイネーター',
    ramp = 'ランページ',
    deci = 'デシメーション',
    raging = 'レイジングアクス',
    -- 両手斧
    shield = 'シールドブレイク',
    ukko = 'ウッコフューリー',
    steel = 'スチールサイクロン',
    uph = 'アップヒーバル',
    -- 両手槍
    cam = 'カムラン',
    penta = 'ペンタスラスト',
    impulse = 'インパルスドライヴ',  -- 弱い？？
    dai = '大車輪',
    -- 両手鎌
    spiral = 'スパイラルヘル',
    cross = 'クロスリーパー',
    ent = 'エントロピー',
    -- 片手刀
    rin = '臨',
    kuu = '空',
    jin = '迅',
    ten = '天',
    shun = '瞬',
    -- 両手刀
    fudo = '祖之太刀・不動',
    enpi = '壱之太刀・燕飛',
    kagero = '四之太刀・陽炎', -- 溶解
    yuki = '七之太刀・雪風', -- 硬化、炸裂
    gekko = '八之太刀・月光', -- 貫通、衝撃
    kasha = '九之太刀・花車', -- 核熱
    hocho = '十一之太刀・鳳蝶', -- 防御力ダウン
    shoha = '十二之太刀・照破', --　防御力カット。格上に強い
    -- 片手棍
    shine = 'シャインストライク',
    realm = 'レルムレイザー',
    moon = 'ムーンライト',
    full = 'フルスイング',
    hexa = 'ヘキサストライク',
    -- 両手棍
    myrkr = 'ミルキル',
    spirit = 'スピリットテーカー',
    cata = 'カタクリスム',
    brain = 'ブレインシェイカー',
    heavy = 'ヘヴィスイング',
    -- 弓
    apex = 'エイペクスアロー',
    -- 射撃(銃)
    leaden = 'レデンサリュート',
    hot = 'ホットショット',
    wild = 'ワイルドファイア',
}

M.weaponskill_target_me_table = {
    "myrkr", "moon",
}

M.get_weapon_skill_usage = function()
    local abilities = windower.ffxi.get_abilities()
    -- local weapon_skill_usage = table.concat(get_keys(M.weaponskill_table), " | ") .. "\n"
    local weapon_skill_usage = "  "
    for key, name in pairs(M.weaponskill_table) do
        for key2, name2 in pairs(abilities.weapon_skills) do
            local n = res_name.weapon_skill_ja(name2)
            if name == n then
                local entry =  key .. " = " .. name
                weapon_skill_usage = weapon_skill_usage .. entry .. "\n"
            end
        end
    end
    return weapon_skill_usage
end

-- 今使える WS のうち一番優先のもの。any_equip なら、装備が合わなくて
-- 撃てない遠隔 WS も候補に入れる
M.get_any_weapon_skill = function(any_equip)
    local abilities = windower.ffxi.get_abilities()
    for k_, k in pairs(prefer_weapon_skill) do
        local v = M.weaponskill_table[k]
        for k2, v2 in pairs(abilities.weapon_skills) do
            local name = res_name.weapon_skill_ja(v2)
            if name == v and (any_equip or weapon_ready(k)) then
                return k
            end
        end
    end
    return nil
end

-- WS を送ったら true。送らなかった (TP 不足・遠い等) 時は false を返し、
-- task はその duration (3 秒) を待たずに次へ進む
M.exec = function()
    if M.weaponskill == nil then
        return false
    end        
    -- 遠隔 WS は合う武器と矢弾を装備している時だけ。無ければ近接の WS にする
    local key = M.weaponskill
    if not weapon_ready(key) then
	key = M.get_any_weapon_skill()
	if key == nil then
	    if control.debug then
		io_chat.infof("WS 見送り: %s を撃てる装備でなく、代わりの WS も無い",
			      M.weaponskill_table[M.weaponskill])
	    end
	    return false
	end
    end
    local mob = windower.ffxi.get_mob_by_target("t")
    if mob == nil then
        return false
    end
    -- mob.distance は距離の2乗なので sqrt する (ac/pos.lua の distance と同じ)
    -- model_size は敵の半径。これを超えて遠いと WS は無効になり、TP だけ
    -- 減る。敵が動いたり遅延したりする分を含めて、余裕はこの程度に抑える
    local dist = math.sqrt(mob.distance)
    local margin = WS_RANGE_MARGIN
    if ranged_ws_keys[key] then
        margin = RANGED_WS_MARGIN
    end
    if dist > mob.model_size + margin then
        if control.debug then
            io_chat.infof("WS 見送り: 遠い dist:%.2f model_size:%.2f",
                          dist, mob.model_size)
        end
        return false
    end
    local player = windower.ffxi.get_player()
    -- 積んでから実行までの間に、前の WS で TP を使い切っていることがある。
    -- 古い要求のまま撃つと「TPが不足」「技は使えなかった」になる
    if player == nil or player.vitals.tp < 1000 then
        return false
    end
--    print(player.vitals.tp)
--    if mob.hpp < math.random(30, 33) and -- 醴泉島かえる
    --    if mob.hpp < math.random(3,5) and -- ウォーAPEXかえる
    --[[
    if mob.hpp < math.random(2,3) and -- ウォーAPEXかえる
        player.vitals.tp < 3000 then
        return false
	end
    ]]
    local wsname = M.weaponskill_table[key]
    local target = "<t>"
    if utils.table.contains(M.weaponskill_target_me_table, key) then
        target = "<me>"
    end
    windower.ffxi.run(false)
    command.send('input /ws ' .. wsname .. ' ' .. target)
    -- 次の魔法まで 3 秒空ける。これは task の duration が守る
    -- (battle/melee の tick_request_ws)。ここで寝ると戦闘の判断も止まる
    return true
end

M.init = function()
    local prev_ws = M.weaponskill
    -- 撃てるものが無くても、覚えている遠隔 WS があれば入れておく。nil だと
    -- 「WS を止めた」扱いになり、後で装備を替えても撃たない
    M.weaponskill = M.get_any_weapon_skill() or M.get_any_weapon_skill(true)
    if M.weaponskill ~= nil and M.weaponskill ~= prev_ws then
	io_chat.print('set any ' .. M.weaponskill .. ' => ' .. M.weaponskill_table[M.weaponskill])
    end
end

return M
