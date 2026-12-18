-- Prob
-- 確率的なコマンド実行

local utils = require 'utils'
local acjob = require 'job'
local merge_lists = utils.table.merge_lists
local task = require 'task'
local io_chat = require 'io/chat'
local res = require 'resources'
local ac_buff = require 'ac/buff'
local ac_party = require 'ac/party'
local control = require 'control'
local M = {}

M.prob_recast_time = {}

-- 強化魔法は、対象にかかっていない時か、残りがこれ (秒) を切った時だけかける
local ENHANCE_REMAIN_SEC = 10
-- 自分がメンバーにかけた時刻。"status id:メンバーの id" => os.time()。
-- メンバーの残り時間は 0x076 に無いので、かけた時刻と効果時間から見積もる
local enhance_cast_at = {}
local enhance_skip_noted = {}  -- debug の「まだ効いている」を出した時刻

-- 強化魔法 (skill 34) を日本語名で引く。強化魔法でなければ nil
local enhance_by_ja = nil
local function enhance_spell(name)
    if enhance_by_ja == nil then
	enhance_by_ja = {}
	for _, sp in pairs(res.spells) do
	    if sp.skill == 34 and sp.ja ~= nil then
		enhance_by_ja[sp.ja] = sp
	    end
	end
    end
    return enhance_by_ja[name]
end

-- 強化魔法をかける必要があるか。強化魔法でない・分からない時は true (今まで通り)。
-- 戻り値: 必要か, かけた時刻を覚えるキー (メンバーにかける時だけ)
--  <me>  : 0x063 の残り秒。かかっていないか、一番長いものが 10 秒を切ったら
--  <pN>  : 0x076 の有無。無ければかける。有れば、自分がかけた時刻から
--          効果時間で残りを見積もり、10 秒を切ったらかける。自分がかけた
--          記録が無い (他の人がかけた) 時は、切れるまで待つ
local function need_enhance(c)
    local name, target = string.match(c, "/ma%s+(%S+)%s+<(%w+)>")
    if name == nil then
	return true
    end
    local spell = enhance_spell(name)
    if spell == nil or spell.status == nil then
	return true
    end
    if target == "me" then
	local remains = ac_buff.self_remains(spell.status)
	if remains == nil or #remains == 0 then
	    return true
	end
	return remains[1] < ENHANCE_REMAIN_SEC
    end
    if string.match(target, "^p%d$") == nil then
	return true
    end
    local member = windower.ffxi.get_party()[target]
    if member == nil or member.id == nil then
	return true
    end
    local key = spell.status..":"..member.id
    local info = ac_party.member_table[member.id]
    if info == nil or info.buffs_at == nil or
	not utils.table.contains(info.buffs or {}, spell.status) then
	return true, key
    end
    local at = enhance_cast_at[key]
    if at == nil then
	return false
    end
    return os.time() - at >= (spell.duration or 0) - ENHANCE_REMAIN_SEC, key
end

-- job = { probPermil(1/1000), recast, command, wait }

local send_command_prob_table = {
    ALL = {
	-- { 200, 900, 'input /item キャパシティリング <me>', 1 },
    },
}

-- サブジョブ用
local send_command_prob_table_sub = { }

-- job_table から取り込む
for k,v in pairs(acjob.job_table) do
    if v.main_job_prob_table ~= nil then
	send_command_prob_table[k] = v.main_job_prob_table
    end
    for i = 1, 6 do
	if (v["mainJobProbTable_" .. i]) ~= nil then
	    send_command_prob_table[k.."_" .. i] = v["mainJobProbTable_" .. i]
	end
    end
    if v.sub_job_prob_table ~= nil then
	send_command_prob_table_sub[k] = v.sub_job_prob_table
    end
end

local is_backline_job = function(job)
    if job == 'WHM' or job == 'RDM' or
    job == 'BLM' or job == 'SCH' or job == 'SMN' then
        return true
    end
    return false
end

M.get_send_command_prob_table = function(main_job, sub_job, rank_in_job)
    local merged = {}
    -- print("rank_in_job", rank_in_job)
    for job, commprob in pairs(send_command_prob_table) do
        if job == main_job or job == main_job..'_'..rank_in_job or job == "ALL" then
            merged = merge_lists(merged, commprob)
        end
    end
    if is_backline_job(main_job) == false and
       is_backline_job(sub_job) == true then
        sub_job = nil
    end
    for job, commprob in pairs(send_command_prob_table_sub) do
        if job == sub_job or job == "ALL" then
            merged = merge_lists(merged, commprob)
        end
    end
    return merged
end 

M.send_command_prob = function(table, period)
    -- print("send_command_prob")
    local rnd = math.random(1, 1000)
    local pp = 0
    local pn
    for i, p_c in ipairs(table) do
        local p = p_c[1]  -- probability
        local r = p_c[2]  -- recast time
        local c = p_c[3]  -- command
        local t = p_c[4]  -- time
	local f = p_c[5]  -- fight reset
	if f == nil then
	    f = false
	end
	if t == nil then
	    io_chat.print(p_c)
	    return
	end
        pn = pp + p*period
        if M.prob_recast_time[c] == nil then
            if pp < rnd and rnd <= pn then
		local need, key = need_enhance(c)
		if not need then
		    -- まだ効いている。再使用待ちは付けず、次の機会にまた見る
		    if control.debug and
			os.time() - (enhance_skip_noted[c] or 0) >= 60 then
			enhance_skip_noted[c] = os.time()
			io_chat.printf("強化: まだ効いているのでかけない %s", c)
		    end
		    return false
		end
		if key ~= nil then
		    enhance_cast_at[key] = os.time()
		end
--                windower.ffxi.run(false)
--                coroutine.sleep(0.5)
                -- command.send(c)
		local level
		if p >= 1000 then
		    level = task.PRIORITY_TOP
		elseif p >= 500 then
		    level = task.PRIORITY_HIGH
		elseif p >= 100 then
		    level = task.PRIORITY_MIDDLE
		else
		    level = task.PRIORITY_LOW
		end
		-- command, delay, duration, period, eachfight
		task.set_task(level,
			     task.new_task(c, 0, t, r, f))
		-- タイマーセット
                M.prob_recast_time[c] = { }
		M.prob_recast_time[c][1] = os.time() + r
		M.prob_recast_time[c][2] = f  -- 戦闘毎にリセットするかフラグ
		-- t 秒の間隔は task の duration が守る。ここで寝ても、コマンドを
		-- 送るのは次の tick の task.tick なので間隔の役には立たず、
		-- 戦闘の判断を t 秒止めるだけだった (ac tick stat で最大 8 秒)
                return true
            end
            pp = pn
	else
	    if M.prob_recast_time[c][1] < os.time() then
		M.prob_recast_time[c] = nil
	    end
        end
    end
    return false
end

M.clear_prob_recast_time = function()
    for i, v in pairs(M.prob_recast_time) do
	local f = v[2]  -- 戦闘毎にリセットするかフラグ
	if f == true then
	    M.prob_recast_time[i] = nil
	end
    end
end

return M
