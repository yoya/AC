#! /usr/bin/lua

package.path = package.path .. ";/home/yoya/git/Windower/Resources/resources_data/?.lua"

local roe_obj, keys = require 'roe_objectives'
local roe_table = {}
for i, r in pairs(roe_obj) do
    table.insert(roe_table, r)
end

table.sort(roe_table, function(a, b) return a.id < b.id end)

for i, r in ipairs(roe_table) do
    print(r.id .. ", -- " .. r.ja)
end
