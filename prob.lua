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
local ac_move = require 'ac/move'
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

-- 「必要な時に使う」行 (ジョブの M.prob_by_need = true) の判定 ----------
-- サイコロを振らず、表の上から順に「今それが必要か」と「今使えるか」を見て、
-- 両方満たす最初の 1 つだけを積む。判定は最初のアクション (; の前) で行い、
-- 何をするかは res (status / duration / recast) から取る:
--   status あり <me> : 0x063 で、無いか残り 10 秒を切っている
--   status あり <pN> : 0x076 で無いか、自分がかけた時刻から見積もった残りが 10 秒を切った
--   status あり <t>  : 今の敵にまだかけていないか、かけてから効果時間が過ぎた
--   status なし      : 行の when が true (無ければ常に必要。リキャストが空けば使う)
-- 行に status = id があれば、res に status が無い JA (ためる等) もその status で見る
-- 行に stack = N があれば、<me> の同じ status が N 個になるまで重ねる (ルーン)
-- 行に when = function(player, member) があれば、それも満たす時だけ使う
-- (member は <pN> の時の get_party() の行)。res に無い名前や <pN>/<me>/<t> 以外の
-- 対象は判定できないので、今まで通りサイコロで扱う
-- 同じグループの強化は重ならず、片方しか効かない (上書きし合う)。グループの
-- 別の status が対象にかかっている間は、その行を必要としない (後回し)。
-- かかっている方が切れたら使う。SCH のグリモア (光/闇) は意図して切り替えて
-- いるので入れない
local EXCLUSIVE_GROUPS = {
    { 36, 66, 444, 445, 446 },                  -- 分身 (ブリンク・空蝉)
    { 119, 120, 121, 122, 123, 124, 125 },      -- ゲイン/ブースト系
    { 100, 101, 102, 103, 104, 105 },           -- バ属性
    { 106, 107, 108, 109, 110, 111, 112, 286 }, -- バ状態異常
    { 94, 95, 96, 97, 98, 99, 277, 278, 279, 280, 281, 282 }, -- エン系
    { 34, 35, 38, 173 },                        -- スパイク系
    { 178, 179, 180, 181, 182, 183, 184, 185,
      589, 590, 591, 592, 593, 594, 595, 596 }, -- 陣
    { 368, 369, 370 },                          -- サンバ
    { 56, 57 },                                 -- バーサク / ディフェンダー
    { 45, 615, 68, 460 },                       -- ためる / ウォークライ / ブラッドレイジ
    { 353, 354 },                               -- 八双 / 星眼
    { 420, 421 },                               -- 陽忍 / 陰忍
    { 417, 418 },                               -- ハートオブソラス / ミゼリ
    { 410, 411 },                               -- 剣の舞い / 扇の舞い
}
local exclusive_group_of = {}  -- status id => そのグループ
for _, g in ipairs(EXCLUSIVE_GROUPS) do
    for _, id in ipairs(g) do
	exclusive_group_of[id] = g
    end
end

-- status と重ならない別の強化が buffs にかかっているか
local function exclusive_conflict(status, buffs)
    local g = exclusive_group_of[status]
    if g == nil then
	return false
    end
    for _, id in ipairs(buffs or {}) do
	if id ~= status and utils.table.contains(g, id) then
	    return true
	end
    end
    return false
end

local NEED_RETRY_SEC = 10  -- 積んだ後、同じ行を見直すまでの秒 (行の wait に足す)
local need_cast_at = {}  -- "status id:敵の id" => os.time()
local need_noted = {}    -- debug の「積む」を出した時刻

local spell_by_ja = nil
local ability_by_ja = nil
local function lookup(kind, name)
    if spell_by_ja == nil then
	spell_by_ja = {}
	for _, sp in pairs(res.spells) do
	    if sp.ja ~= nil and spell_by_ja[sp.ja] == nil then
		spell_by_ja[sp.ja] = sp
	    end
	end
	ability_by_ja = {}
	for _, a in pairs(res.job_abilities) do
	    local prev = ability_by_ja[a.ja]
	    if a.ja ~= nil and (prev == nil or (prev.status == nil and a.status ~= nil)) then
		ability_by_ja[a.ja] = a
	    end
	end
    end
    if kind == "ma" or kind == "nin" then
	return spell_by_ja[name]
    elseif kind == "ja" or kind == "pet" then
	return ability_by_ja[name]
    end
    return nil
end

-- 行の最初のアクション。判定できなければ nil
local function need_action(c)
    local kind, name, target = string.match(c, "^%s*input%s+/(%a+)%s+([^%s<;]+)%s+<(%w+)>")
    if kind == nil then
	return nil
    end
    if target ~= "me" and target ~= "t" and string.match(target, "^p%d$") == nil then
	return nil
    end
    local act = lookup(kind, name)
    if act == nil then
	return nil
    end
    return { act = act, is_spell = (kind == "ma" or kind == "nin"),
	     is_pet = (kind == "pet"), target = target }
end

-- 今使えるか (覚えている・レベル・MP/TP・リキャスト・沈黙/アムネジア)
local function need_ready(a, player)
    if a.is_spell then
	return ac_move.can_cast_spell(a.act.id)
    end
    if a.is_pet and windower.ffxi.get_mob_by_target("pet") == nil then
	return false  -- ペットへの指示はペットがいる時だけ
    end
    local abilities = windower.ffxi.get_abilities()
    local recasts = windower.ffxi.get_ability_recasts()
    -- ペットへの指示が get_abilities に載るかは分からないので、習得は見ない
    if abilities == nil or abilities.job_abilities == nil or recasts == nil or
	(not a.is_pet and not utils.table.contains(abilities.job_abilities, a.act.id)) or
	(recasts[a.act.recast_id] or 1) > 0 or
	utils.table.contains(player.buffs or {}, 16) or  -- アムネジア
	player.vitals.tp < (a.act.tp_cost or 0) then
	return false
    end
    return true
end

-- 今それが必要か。戻り値: 必要か, かけた時刻を覚えるキー
local function need_now(a, entry, player)
    local member = nil
    if a.target ~= "me" and a.target ~= "t" then
	member = windower.ffxi.get_party()[a.target]
	if member == nil or member.id == nil then
	    return false  -- その枠に誰もいない
	end
    end
    if entry.when ~= nil and not entry.when(player, member) then
	return false
    end
    local status = entry.status or a.act.status
    if status == nil then
	return true
    end
    if a.target == "me" and exclusive_conflict(status, player.buffs) then
	return false
    end
    if member ~= nil then
	local info = ac_party.member_table[member.id]
	if info ~= nil and exclusive_conflict(status, info.buffs) then
	    return false
	end
    end
    if a.target == "me" then
	-- かかっているかは player.buffs で見る。0x063 に残り時間が載らない
	-- バフ (ブリンク・アクアベール等) は、かかっている間は必要としない
	if not utils.table.contains(player.buffs or {}, status) then
	    return true
	end
	if entry.stack ~= nil then
	    local n = 0
	    for _, id in ipairs(player.buffs or {}) do
		if id == status then
		    n = n + 1
		end
	    end
	    if n < entry.stack then
		return true
	    end
	end
	local remains = ac_buff.self_remains(status)
	if remains == nil or #remains == 0 then
	    return false
	end
	return remains[1] < ENHANCE_REMAIN_SEC
    end
    if a.target == "t" then
	local mob = windower.ffxi.get_mob_by_target("t")
	if mob == nil then
	    return false
	end
	local key = status..":"..mob.id
	local at = need_cast_at[key]
	return at == nil or os.time() - at >= (a.act.duration or 0), key
    end
    -- <pN>: 強化魔法と同じ見積もり。記録は enhance_cast_at と共用
    local key = status..":"..member.id
    local info = ac_party.member_table[member.id]
    if info == nil or info.buffs_at == nil or
	not utils.table.contains(info.buffs or {}, status) then
	return true, key
    end
    local at = enhance_cast_at[key]
    if at == nil then
	return false
    end
    return os.time() - at >= (a.act.duration or 0) - ENHANCE_REMAIN_SEC, key
end

local function prob_level(p)
    if p >= 1000 then
	return task.PRIORITY_TOP
    elseif p >= 500 then
	return task.PRIORITY_HIGH
    elseif p >= 100 then
	return task.PRIORITY_MIDDLE
    end
    return task.PRIORITY_LOW
end

-- 「必要な時に使う」行を上から見て、最初の 1 つを積む。積んだら true
local function send_command_need(table)
    local player = windower.ffxi.get_player()
    if player == nil then
	return false
    end
    for _, p_c in ipairs(table) do
	local c = p_c[3]
	local rt = M.prob_recast_time[c]
	if rt ~= nil and rt[1] < os.time() then
	    M.prob_recast_time[c] = nil
	    rt = nil
	end
	local a = p_c.by_need and rt == nil and need_action(c) or nil
	if a ~= nil and need_ready(a, player) then
	    local need, key = need_now(a, p_c, player)
	    if need then
		if key ~= nil then
		    if a.target == "t" then
			need_cast_at[key] = os.time()
		    else
			enhance_cast_at[key] = os.time()
		    end
		end
		local t = p_c[4]
		local f = p_c[5] == true
		-- command, delay, duration, period, eachfight
		task.set_task(prob_level(p_c[1]), task.new_task(c, 0, t, 0, f))
		-- 次に見直すまで。status のある行は判定で止まるので短く、
		-- status の無い行 (when や敵への攻撃) は行の再使用秒を使う
		local wait = (p_c.status or a.act.status) ~= nil and (t + NEED_RETRY_SEC) or p_c[2]
		M.prob_recast_time[c] = { os.time() + wait, f }
		if control.debug and os.time() - (need_noted[c] or 0) >= 10 then
		    need_noted[c] = os.time()
		    io_chat.printf("prob: 必要なので積む %s", c)
		end
		return true
	    end
	end
    end
    return false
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
-- M.prob_by_need のジョブは、その表の行に by_need を付ける
local function mark_by_need(v, tbl)
    if v.prob_by_need and tbl ~= nil then
	for _, p_c in ipairs(tbl) do
	    p_c.by_need = true
	end
    end
end

for k,v in pairs(acjob.job_table) do
    mark_by_need(v, v.main_job_prob_table)
    mark_by_need(v, v.sub_job_prob_table)
    for i = 1, 6 do
	mark_by_need(v, v["mainJobProbTable_" .. i])
    end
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
    if send_command_need(table) then
	return true
    end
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
	if p_c.by_need and need_action(c) ~= nil then  -- luacheck: ignore 542
	    -- 「必要な時に使う」行は send_command_need が扱う。サイコロの幅にも入れない
	elseif M.prob_recast_time[c] == nil then
	    pn = pp + p*period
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
		-- command, delay, duration, period, eachfight
		task.set_task(prob_level(p),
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
