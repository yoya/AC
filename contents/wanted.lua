local M = {}

local utils = require 'utils'
local runner = require 'runner'
local control = require 'control'
local io_net = require 'io/net'
local keyboard = require 'keyboard'
local push_keys = keyboard.push_keys

M.wanted_mobs = {
    "Vedrfolnir" -- テリガン
}

function M.tick(player)
    if not control.auto or not control.attack then return end
    -- "Ethereal Junction" then
    local jct_name = "Ethereal Junction"
    local jct = windower.ffxi.get_mob_by_name(jct_name)
    if jct ~= nil and jct.valid_target then
	io_net.target_by_mob(jct)
    end
    local t = windower.ffxi.get_mob_by_target("t")
    if t ~= nil and t.name == jct_name and t.valid_target then
	-- 触って選ぶまで数秒待つので、レーンの中断不可ジョブにして戻る
	runner.start("wanted junction", function()
	    utils.target_lockon(true)
	    windower.ffxi.run(true)
	    runner.wait(1)
	    windower.ffxi.run(false)
	    push_keys({"enter"})
	    runner.wait(1)
	    push_keys({"up", "enter"})
	    runner.wait(3)
	end, {interruptible = false,
	      -- 途中で中断されると run(true) のまま残るので止める
	      on_end = function() windower.ffxi.run(false) end})
    end
end

return M
