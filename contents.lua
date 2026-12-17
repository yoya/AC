local M = {}
__AC = __AC or {}
__AC.contents = M

local io_chat = require 'io/chat'
local incoming_text = require 'incoming/text'
local runner = require 'runner'

-- Idle, Leveling, Ambus, Works, Mission, ...
M.Idle        =  1
M.Leveling    =  2  -- レベル上げ
M.Ambus       =  3  -- アンバス
M.Works       =  4  -- ワークス
M.Trove       =  5  -- AMANトローブ
M.Mission     =  6
M.Abyssea     =  7  -- アビセア(黄色発光含む予定)
M.Garden      =  8  -- モグガーデン
M.Trial       =  9  -- 試練(各属性プロトクリスタル)
M.Raives      = 10  -- コロナイズ/レイアレイブス
M.WKR         = 11  -- ワイルドキーパーレイブス
M.LoginPoint  = 12
M.Vagary      = 13  -- ベガリーインスペクター
M.Synergy     = 14  -- 窯錬成 (スキル上げ)
M.Redeem      = 15  -- 換金(エミネンス/ユニティポイント)
M.GobMys      = 16  -- ゴブの不思議箱 (Gobbie Mystery Box)
M.UnityWanted = 17  -- ユニティ・ウォンテッド
M.Sortie      = 18  -- ソーティ
M.ChocoboRace = 19  -- チョコボレース
M.Peculiar    = 20  -- 珍妙なモンスターを討伐せよ
M.Chaos       = 21  -- カオス戦、エンブリオ
M.Auction     = 22  -- オークション

M.all_contents = { M.Idle, M.Leveling, M.Ambus, M.Works, M.Trove,  M.Mission, M.Abyssea, M.Garden, M.Trial, M.Raives, M.WKR, M.LoginPoint, M.Vagary, M.Synergy, M.Redeem, M.GobMys, M.UnityWanted, M.Sortie, M.ChocoboRace, M.Peculiar, M.Chaos, M.Auction }

M.ambus   = require 'contents/ambus'
M.trial   = require 'contents/trial'
M.garden  = require 'contents/garden'
M.raives  = require 'contents/raives'
M.wkr     = require 'contents/wkr'
M.vagary  = require 'contents/vagary'
M.synergy = require 'contents/synergy'
M.trove   = require 'contents/trove'
M.abyssea = require 'contents/abyssea'
M.redeem  = require 'contents/redeem'
M.wanted  = require 'contents/wanted'
M.sortie  = require 'contents/sortie'
M.chocobo = require 'contents/chocobo'
M.level   = require 'contents/level'
M.chaos   = require 'contents/chaos'
M.peculiar = require 'contents/peculiar'
M.contents_table = {
    -- モードが必要なだけで特別な処理のないcontentsは、ここに追加しない
    [M.Leveling]    = M.level,
    [M.Ambus]       = M.ambus,
    [M.Trial]       = M.trial,
    [M.Garden]      = M.garden,
    [M.Trove]       = M.trove,
    [M.Abyssea]     = M.abyssea,
    [M.Raives]      = M.raives,
    [M.WKR]         = M.wkr,
    [M.Vagary]      = M.vagary,
    [M.Synergy]     = M.synergy,
    [M.Redeem]      = M.redeem,
    [M.UnityWanted] = M.wanted,
    [M.Sortie]      = M.sortie,
    [M.ChocoboRace] = M.chocobo,
    [M.Chaos]       = M.chaos,
    [M.Peculiar]    = M.peculiar,
}
for c, m in pairs(M.contents_table) do
    m.parent = M
end

-- 実効値。読むのはここ。書き換えは set_type / set_zone_override 経由で。
M.type = M.Idle
-- ac contents で指定した値
M.user_type = M.Idle
-- ゾーン由来の一時的な上書き。nil なら上書きなし
M.zone_override = nil

M.name_table = {
    [M.Idle]        = {'Idle', '', nil},
    [M.Leveling]    = {'Leveling', 'level'},
    [M.Ambus]       = {"Ambus", 'am'},
    [M.Works]       = {'Works', 'wo'},
    [M.Trove]       = {'Trove', 'tro'},
    [M.Mission]     = {'Mission', 'miss', 'mi'},
    [M.Abyssea]     = {'Abyssea', 'abys', 'aby', 'ab'},
    [M.Garden]      = {'MogGarden', 'garden', 'ga'},
    [M.Trial]       = {'Trial', 'tri'},
    [M.Raives]      = {'Raives', 'rai'},
    [M.WKR]         = {'WKR'},
    [M.LoginPoint]  = {'LoginPoint', 'login', 'logpo', 'log'},
    [M.Vagary]      = {'Vagary', 'vag'},
    [M.Synergy]     = {'Synergy', 'syn'},
    [M.Redeem]      = {'Redeem', 'rede'},
    [M.GobMys]      = {'GobMys', 'gob'},
    [M.UnityWanted] = {'UnityWanted', 'wanted', 'wa'},
    [M.Sortie]      = {'Sortie', 'sort', 'sor', 'so'},
    [M.ChocoboRace] = {'ChocoboRace', 'chocobo', 'choco', 'race'},
    [M.Peculiar]    = {'Peculiar', 'pecu', 'pec'},
    [M.Chaos]       = {'Chaos', 'cha'},
    [M.Auction]      = {'Auction', 'auc'},
}

M.incoming_text_listener_id = nil

-- 実効値を c にする。contents_out / contents_in と listener の付け外しを行う。
-- force は実効値が変わらない時も入り直す (ゾーン再入場で contents_in を読ませる為)
local function apply(c, force)
    local prev_contents = M.type
    if prev_contents == c and not force then
	return
    end
    local prev_c = M.contents_table[prev_contents]
    if prev_c ~= nil and prev_c.contents_out ~= nil then
	prev_c.contents_out()
    end
    if M.incoming_text_listener_id ~= nil then
	incoming_text.remove_listener(M.incoming_text_listener_id)
	M.incoming_text_listener_id = nil
    end
    M.type = c
    local next_c = M.contents_table[c]
    if next_c ~= nil then
	if next_c.contents_in ~= nil then
	    next_c.contents_in()
	end
	local incoming_text_handler = next_c.incoming_text_handler
	if incoming_text_handler ~= nil then
	    M.incoming_text_listener_id = incoming_text.add_listener("", incoming_text_handler)
	end
    end
end
-- ゾーン由来の上書きがあればそれを、無ければユーザ指定を実効値にする
local function refresh(force)
    apply(M.zone_override or M.user_type, force)
end

-- ユーザ指定を変える (ac contents)
function M.set_type(c)
    M.user_type = c
    refresh(false)
end

-- ゾーン由来の上書きをセットする。zone_in から呼ぶ。
-- ユーザ指定は保持されるので、退避・復元は要らない
function M.set_zone_override(c)
    M.zone_override = c
    refresh(true)
end

-- ゾーン由来の上書きを外す。zone_out から呼ぶ
function M.clear_zone_override()
    if M.zone_override == nil then
	return
    end
    M.zone_override = nil
    refresh(false)
end

-- ac cont <name> で指定された時。指定が今と同じでも、指定された contents の
-- contents_set を呼ぶ (contents_in は変わった時とゾーン再入場の時だけ)
function M.set_contents(name)
    for c, names in pairs(M.name_table) do
	for _, n in ipairs(names) do
	    if name:lower() == n:lower() then
		M.set_type(c)
		local t = M.contents_table[c]
		if t ~= nil and t.contents_set ~= nil then
		    t.contents_set()
		end
		return true
	    end
	end
    end
    return false
end

function M.tick(player)
    if M.type == M.Idle then
	return
    end
    if M.contents_table[M.type] == nil then
	return  -- 未対応
    end
    local tick = M.contents_table[M.type].tick
    if tick ~= nil then
	tick(player)
    end
end

function M.npc_action_handler(zone, mob)
    for _, c in pairs(M.contents_table) do
	if c.npc_action_handlers ~= nil then
	    for name, handler in pairs(c.npc_action_handlers) do
		if mob.name == name then
		    -- ハンドラは NPC のメニューを操作して長く待つ (synergy 等)。
		    -- レーンの中断不可ジョブとして起動して戻る。走っている間
		    -- tick は体を動かす処理をしない (runner.exclusive)
		    runner.start("npc "..name, function()
			handler(zone, mob)
		    end, {interruptible = false})
		end
	    end
	end
    end
end

function M.zone_in()
    local c = M.contents_table[M.type]
    if c == nil then return end
    if c.zone_in ~= nil then
	c.zone_in()
    end
end

function M.zone_out()
    local c = M.contents_table[M.type]
    if c == nil then return end
    if c.zone_out ~= nil then
	c.zone_out()
    end
end

function M.login()
    local c = M.contents_table[M.type]
    if c == nil then return end
    if c.login ~= nil then
	c.login()
    end
end
function M.logout()
    local c = M.contents_table[M.type]
    if c == nil then return end
    if c.logout ~= nil then
	c.logout()
    end
end

function M.get_contents_by_name(name)
    -- print("contents.get_contents_by_name(name)", name)
    local names = M.name_table[M.type]
    if names == nil then return false end
    for i, n in ipairs(names) do
	if name == nil or n == nil or
	    type(name) ~= 'string' or type(n) ~= 'string' then
	    io_chat.error("name == nil or n == nil", name, n)
	    break
	end
	if name:lower() == n:lower() then
	    return M.type, M.contents_table[M.type]
	end
    end
    return 0, nil
end

function M.match_contents_name(name)
    -- print("contents.match_contents_name(name)", name)
    local i = M.get_contents_by_name(name)
    if i == M.type then
	return true
    end
    return false
end

local function type_name(c)
    local names = M.name_table[c]
    if names == nil then
	return "<nil>"
    end
    return names[1]
end

function M.show_contents()
    if M.zone_override ~= nil then
	io_chat.infof("Contents: %s (ゾーン指定。ここを出ると %s に戻る)",
		      type_name(M.zone_override), type_name(M.user_type))
    else
	io_chat.infof("Contents: %s", type_name(M.type))
    end
end

function M.list_contents()
    local str = ''
    for c, names in pairs(M.name_table) do
	str = str .. names[1] .. " "
    end
    io_chat.infof("list_contents: %s", str)
end

return M
