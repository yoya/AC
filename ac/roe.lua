-- エミネンス・レコード (RoE) の目標
--
-- ルーチン的な目標 (デイリー / マンスリー) を、設定されていなければ自動で
-- 設定する (issue #3)。どれを設定するかは ROUTINE で決める (ハードコード)。
-- 目標の設定 (0x10C) と、今の目標 (0x111) / 達成済み (0x112) の読み方は
-- Windower の roe アドオンに倣った。

local M = {}

-- packets は pack も読み込む。data:unpack の b12b20 などの書式はそれで使える
local packets = require 'packets'
local io_chat = require 'io/chat'

-- 自動で設定する目標。res/roe_objectives.lua の id。上から順に設定するので、
-- 枠 (MAX_ACTIVE) が埋まったら残りは設定されない。順番が優先順位になる。
-- roe アドオンの data/settings.xml の routine プロファイルから写した (38 個)
M.ROUTINE = {
    3000,  -- ユニティチャットで発言するA(UC)
    3001,  -- ユニティメンバーとパーティを組むA(UC)
    3002,  -- モンスター討伐数合計A(UC)
    3003,  -- アクアン類を倒すA(UC)
    3009,  -- ユニティチャットで発言するB(UC)
    3011,  -- モンスター討伐数合計B(UC)
    3018,  -- ユニティチャットで発言するC(UC)
    3019,  -- ユニティメンバーとパーティを組むC(UC)
    3020,  -- モンスター討伐数合計C(UC)
    3029,  -- モンスター討伐数合計D(UC)
    3031,  -- アクアン類を物理ダメージで倒すD(UC)
    3036,  -- ユニティチャットで発言するE(UC)
    3037,  -- ユニティメンバーとパーティを組むE(UC)
    3038,  -- モンスター討伐数合計E(UC)
    3045,  -- ユニティチャットで発言するF(UC)
    3047,  -- モンスター討伐数合計F(UC)
    3055,  -- ユニティリーダーフェイスと討伐A(UC)
    3056,  -- ユニティリーダーフェイスと討伐B(UC)
    3057,  -- ユニティリーダーフェイスと討伐C(UC)
    3058,  -- ユニティリーダーフェイスと討伐D(UC)
    3059,  -- ユニティリーダーフェイスと討伐E(UC)
    3060,  -- ユニティリーダーフェイスと討伐F(UC)
    3492,  -- HP回復(UC)
    3498,  -- 両手棍ウェポンスキル使用回数(UC)
    3502,  -- HP回復(UC)
    3507,  -- マジックバースト(UC)
    3512,  -- HP回復(UC)
    3522,  -- HP回復(UC)
    3527,  -- マジックバースト(UC)
    3532,  -- HP回復(UC)
    3542,  -- HP回復(UC)
    3547,  -- マジックバースト(UC)
    3548,  -- 片手棍ウェポンスキル使用回数(UC)
    3552,  -- HP回復(UC)
    3779,  -- ゴブリンの不思議箱(M)
    3782,  -- チョコボレース(M)
    4082,  -- モンスター討伐数合計(D)
    4083,  -- 強化をかける(D)
}

-- 自動で設定するか (ac roe on / off)
M.enabled = true

-- 同時に設定できる目標の数
local MAX_ACTIVE = 30
-- 設定を送る間隔 (秒)。1 回に 1 つだけ送る
local ACCEPT_INTERVAL_SEC = 2

local active = nil     -- 今の目標 id => 進捗。0x111 が届くまで nil (分からない)
local complete = {}    -- 達成済みの目標 id => true (0x112)
local sent = {}        -- 設定を送った目標 id => true。0x112 が届くまで送り直さない
local last_sent_at = nil
local full_warned = false

-- 0x111 (今の目標) の生データを読む
function M.on_active_packet(data)
    active = {}
    for i = 1, MAX_ACTIVE do
	local id, progress = data:unpack('b12b20', 5 + (i - 1) * 4)
	if id ~= nil and id > 0 then
	    active[id] = progress
	end
    end
end

-- 0x112 (達成済みの目標のビット列。4 回に分けて 1024 個ずつ届く) の生データを読む
function M.on_log_packet(data)
    local order = data:unpack('H', 133)
    local bits = { data:unpack(string.rep('b1', 1024), 4) }
    for k, v in ipairs(bits) do
	complete[k - 1 + 1024 * order] = (v == 1)
    end
    -- 達成済みの記録が新しくなったので、反映されなかった目標も送り直してよい
    sent = {}
end

-- アドオンのロード時。直前に届いていた 0x111 を読む (0x112 は届くまで分からない)
function M.load()
    local last = windower.packets.last_incoming(0x111)
    if last ~= nil then
	M.on_active_packet(last)
    end
end

local function name_of(id)
    local res = require 'resources'
    local o = res.roe_objectives and res.roe_objectives[id]
    return o ~= nil and o.ja or tostring(id)
end

-- tick から呼ぶ。即時 (sleep しない)。ROUTINE のうち設定されていない目標を
-- ACCEPT_INTERVAL_SEC ごとに 1 つ設定する
function M.tick()
    if not M.enabled or active == nil then
	return
    end
    local now = os.clock()
    if last_sent_at ~= nil and now - last_sent_at < ACCEPT_INTERVAL_SEC then
	return
    end
    local count = 0
    for _ in pairs(active) do
	count = count + 1
    end
    for _, id in ipairs(M.ROUTINE) do
	if active[id] == nil and not complete[id] and not sent[id] then
	    if count >= MAX_ACTIVE then
		if not full_warned then
		    full_warned = true
		    io_chat.warnf("エミネンス目標: 枠がいっぱいなので %s を設定しない",
				  name_of(id))
		end
		return
	    end
	    packets.inject(packets.new('outgoing', 0x10C, { ['RoE Quest'] = id }))
	    sent[id] = true
	    last_sent_at = now
	    io_chat.infof("エミネンス目標: %s を設定する", name_of(id))
	    return
	end
    end
end

-- ac roe: ROUTINE の目標の状態を表示する
function M.show()
    io_chat.infof("エミネンス目標の自動設定: %s", M.enabled and "on" or "off")
    if active == nil then
	io_chat.info("  今の目標がまだ分からない (0x111 が届いていない)")
    end
    for _, id in ipairs(M.ROUTINE) do
	local state
	if active ~= nil and active[id] ~= nil then
	    state = "設定済み 進捗 "..active[id]
	elseif complete[id] then
	    state = "達成済み"
	elseif sent[id] then
	    state = "設定を送った (反映待ち)"
	else
	    state = "未設定"
	end
	io_chat.printf("  %d %s: %s", id, name_of(id), state)
    end
end

return M
