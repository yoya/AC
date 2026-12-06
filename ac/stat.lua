-- 統計情報。
-- 倒した敵の count とか

-- このファイルの中だけで使う関数。定義 (function 名前) より前で使う所が
-- あるので、先に local で宣言しておく (グローバルにしない)
local table_has_data
local M = {
    DefeatedEnemyTable = {},
    FallingEnemyTable = {},
    WSCount = 0,
}

local io_chat = require 'io/chat'
local aczone = require 'zone'

function M.init()
    M.DefeatedEnemyTable = {}
    M.FallingEnemyTable = {}
    M.WSCount = 0
end

function M.defeat(name)
    if M.DefeatedEnemyTable[name] == nil then
	M.DefeatedEnemyTable[name] = 1
    else
	M.DefeatedEnemyTable[name] = M.DefeatedEnemyTable[name] + 1
    end
end

function M.falling(name)
    if M.FallingEnemyTable[name] == nil then
	M.FallingEnemyTable[name] = 1
    else
	M.FallingEnemyTable[name] = M.FallingEnemyTable[name] + 1
    end
end

function M.ws()
    M.WSCount = M.WSCount + 1
end

function table_has_data(t)
    return next(t) ~= nil
end

function M.print()
    local total = 0
    local datetime = os.date("%X", os.time())
    -- if #M.DefeatedEnemyTable == 0 then -- 駄目
    if table_has_data(M.DefeatedEnemyTable) == false then
	io_chat.print("=== Defeated Enemy Zero === "..datetime);
    else
	io_chat.set_next_color(5)
	io_chat.print("=== Defeated Enemy Table === " .. datetime);
	for name, count in pairs(M.DefeatedEnemyTable) do
	    io_chat.set_next_color(6)
	    io_chat.print(name .. ": "..count);
	    total = total + count
	end
	io_chat.set_next_color(5)
	io_chat.print("=> Total: "..total);
	for name, count in pairs(M.FallingEnemyTable) do
	    io_chat.set_next_color(3)
	    io_chat.print("### Falling "..name .. ": "..count);
	    total = total + count
	end
    end
    if M.WSCount > 0 then
	io_chat.print("### WS Count =  "..M.WSCount)
    end
    aczone.event_handler("statprint")
end

return M
