-- 珍妙なモンスターを討伐せよ！ (cont pec)
-- 入ったら RC アドオンに、I〜XII の目標を 1 から順に設定させる。
-- RC を読み込んでいなければ、rc コマンドが無いだけで何も起きない。

local M = {}

local command = require 'command'

function M.contents_in()
    command.send("rc pec")
end

return M
