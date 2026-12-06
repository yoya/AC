-- 行動を判断する為の監視データ
-- 最後に WS をうった時間とか。

local utils = require 'utils'
local control = require 'control'
local io_chat = require 'io/chat'
local task = require 'task'
local ac_party = require 'ac/party'
local iam_leader = ac_party.iam_leader

-- このファイルの中だけで使う関数。定義 (function 名前) より前で使う所が
-- あるので、先に local で宣言しておく (グローバルにしない)
local is_alliance_joined
local M = {
    ws_time = 0,
    sc_time = 0,
    sc_attr = 0,
    mb_time = 0,
}

utils.inspect = M

M.skillchain_table = {
    {en="Light", ja="光", magic="サンダー"}, -- 1
    {en="Darkness", ja="闇", magic="ブリザド"}, -- 2
    {en="Gravitation", ja="重力", magic="ストーン"}, -- 3
    {en="Fragmentation", ja="分解", magic="サンダー"} , -- 4
    {en="Distortion", ja="湾曲", magic="ブリザド"}, -- 5
    {en="Fusion", ja="核熱", magic="ファイア"}, -- 6
    {en="Compression", ja="収縮", magic="ブリザド"}, -- 7
    {en="Liquefaction", ja="溶解", magic="ファイア"},
    {en="Induration", ja="硬化", magic="ブリザド"},
    {en="Reverberation", ja="振動", magic="ウォータ"},
    {en="Transfixion", ja="貫通", magic="サンダー"},
    {en="Scission", ja="切断", magic="ストーン"},
    {en="Detonation", ja="炸裂", magic="エアロ"},
    {en="Impaction", ja="衝撃", magic="サンダー"},
    {en="Radiance", ja="極光", magic="サンダー"},
    {en="Umbra", ja="黒闇", magic="ブリザド"},
}

function M.ws(id)
    local now = os.time()
    -- 他パーティの WS でも自分の WS が抑制されるので、味方の WS だけ記録する
    if not ac_party.is_member_id(id) then
	return
    end
    M.ws_time = now
    local mob = windower.ffxi.get_mob_by_id(id)
    if mob.name == "Monberaux" then
	return
    end
    -- io_chat.set_next_color(6)
    --io_chat.printf("[%s] ws(%s) ", datetime, mob.name)
end

function M.sc(message, attr)
    local now = os.time()
    M.sc_time = now
    M.sc_attr = attr
    local datetime = os.date("%X", now)
    local sc = M.skillchain_table[attr]
    if sc == nil then
	io_chat.noticef("[%s] mesg(%d) 連携(%d) sc == nil",
			datetime, message, attr)
    else
	if control.debug then
	    io_chat.infof("[%s] mesg(%d) 連携(%d:%s) => %s",
			  datetime, message, attr, sc.ja, sc.magic)
	else
	    io_chat.infof("[%s] 連携(%d:%s) => %s",
			  datetime, attr, sc.ja, sc.magic)
	end
    end
end

function M.mb(duration)
    M.mb_time = os.time() + duration
end

M.alliance_table = {}

function is_alliance_joined(alliance_table)
    for id, member in pairs(alliance_table) do
	if M.alliance_table[id] == nil then
	    -- print("found", id)
	    return true  -- メンバーが増えてる
	end
    end
    return false
end

function M.party_update(alliance_table)
    if is_alliance_joined(alliance_table) and iam_leader() then
	io_chat.print("パーティorアライアンスのメンバー追加")
	local remain_list = { 90, 60, 30, 10, 3 }
	for i, remain in ipairs(remain_list) do
	    local c = "//echo フェイス呼び出し可能@"..remain.."秒"
	    local delay = 120-remain
	    -- io_chat.print(c)
	    task.remove_task_simple(c)
	    task.set_task_simple(c, delay, 1)
	end
    end
    M.alliance_table = alliance_table
end

return M
