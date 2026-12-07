local aczone = require 'zone'
local runner = require 'runner'
local ac_pos = require 'ac/pos'
local ac_move = require 'ac/move'
local ac_stat = require 'ac/stat'
local io_chat = require 'io/chat'
local command = require 'command'
local ac_party = require 'ac/party'
local iam_leader = ac_party.iam_leader
local task = require 'task'
local control = require 'control'
local contents = require 'contents'
local incoming_text = require 'incoming/text'
local pstatus = require 'player_status'
local acitem = require 'item'
local pull = require 'pull'
local role_Leader = require 'role/Leader'
local role_Follower = require 'role/Follower'
local zonein = require 'zone/zonein'

local M = {}

-- 位置を覚えている追従処理を初期に戻す。ゾーン移動やワープの後は、覚えた
-- 座標が別の場所を指すので、放っておくとそこへ走り続ける
local function reset_role_move()
    role_Leader.reset_move()
    role_Follower.reset_move()
end

M.incoming_text_listener_id = nil

-- zone_in を実行したゾーン。zone_out はこれを基準に呼び、zone_in とペアにする。
-- windower の prev_zone はログイン直後に zone と同じ値になるので、これが
-- ログインか同じゾーン内の遷移かの判断にも使う (zone_change_handler)
M.current_zone = nil

-- 自動移動の起動世代。ゾーン移動やワープの度に進める
M.auto_move_seq = 0

-- 同一ゾーン内のワープ検出用。warp_handler_tick が毎 tick 更新する
M.prev_zone = nil
M.prev_pos = nil

-- ゾーンイン完了 (0x011) を待っている自動移動の起動世代。待っていなければ nil。
-- 待っている間の座標の跳びは読み込みによるもので、ワープではない
M.zone_in_wait_seq = nil

-- キャラを切り替えてもアドオンは動き続けるので、ログアウトで状態を捨てる。
-- 残っていると、次のログインが前のキャラと同じゾーンだった時に、同一ゾーン
-- 内の遷移 (モグハウスの出入り) と区別できなくなる
function M.logout()
    M.current_zone = nil
    M.prev_zone = nil
    M.prev_pos = nil
    M.zone_in_wait_seq = nil
    zonein.reset()
    reset_role_move()
end

local function pos_str(pos)
    if pos == nil then
	return "(nil)"
    end
    if type(pos) ~= "table" then
	return "(no table)"
    end
    if pos.x == nil then
	return "(nopos)"
    end
    local str = math.round(pos.x,2) .. "," .. math.round(pos.y,2)
    if pos.z ~= nil then
	str = str .. "," .. math.round(pos.z, 2)
    end
    return str
end

-- automatic_routes のエントリは route 単体か、その配列。配列に揃える
local function route_list(entry)
    if entry.route ~= nil then
	return { entry }
    end
    return entry
end

-- essential_points の判定距離。d / dx / dy がひとつも無ければ 2
local function near_args(fp)
    if fp.d == nil and fp.dx == nil and fp.dy == nil then
	return 2, nil, nil
    end
    return fp.d, fp.dx, fp.dy
end

-- zone_from: 正ならその zone から来た時だけ有効、負ならその zone から来た時は無効。
-- 配列も書ける。正はどれか1つから来た時だけ有効、負はどれから来ても無効
local function skip_by_zone_from(t, prev_zone)
    if t.zone_from == nil or prev_zone == nil then
	return false
    end
    local zones = t.zone_from
    if type(zones) ~= "table" then
	zones = { zones }
    end
    local has_positive = false
    local matched = false
    for _, z in ipairs(zones) do
	if z > 0 then
	    has_positive = true
	    if z == prev_zone then
		matched = true
	    end
	elseif -z == prev_zone then
	    return true
	end
    end
    return has_positive and not matched
end

-- item: そのアイテムを持っている時だけ有効。配列ならどれか1つ持っていれば良い。
-- 探すのはかばんと持ち歩きバッグだけ。金庫の中は持っている事にしない
local function has_item(item)
    local ids = item
    if type(item) ~= "table" then
	ids = { item }
    end
    for _, id in ipairs(ids) do
	if acitem.inventory_has_item(id) or acitem.bags_has_item(id) then
	    return true
	end
    end
    return false
end

-- contents: そのコンテンツの時だけ有効。配列ならどれか1つに一致すれば良い
local function match_contents(name)
    local names = name
    if type(name) ~= "table" then
	names = { name }
    end
    for _, n in ipairs(names) do
	if contents.match_contents_name(n) then
	    return true
	end
    end
    return false
end

-- contents / item の条件を全て満たすか。指定が無い条件は満たしているとみなす
local function match_condition(t)
    if t.contents ~= nil and not match_contents(t.contents) then
	return false
    end
    if t.item ~= nil and not has_item(t.item) then
	return false
    end
    return true
end

local function can_exec(f, t)
    if t.leader_only == true and not iam_leader() then
	io_chat.infof("移動するのはリーダーだけ: %s => %s", f, t.route)
	return false
    end
    if t.need_level ~= nil then
	local player = windower.ffxi.get_player()
	local level = player and player.main_job_level
	if level == nil or level < t.need_level then
	    io_chat.infof("移動するのに level %d 必要: %s => %s",
			  t.need_level, f, t.route)
	    return false
	end
    end
    return true
end

-- ひとつの essential_point の route 群から実行するものを1つ選ぶ。
-- disabled = true のものは無効。存在しないルート名を書いて無効化する
-- ハックがあったので、意図を書ける形にしたもの。
-- 条件 (contents / item) 付きの一致を、条件なしより優先する。
-- 一致があるならそれだけを見る。leader_only や need_level で
-- 実行できない時に条件なしの既定ルートへ落とさない為
local function pick_route(f, entry, prev_zone)
    local matched = nil    -- 条件付きで、条件を満たしたもの
    local fallback = nil   -- 条件指定なし
    for _, t in ipairs(route_list(entry)) do
	if t ~= nil and t.disabled ~= true and
	    not skip_by_zone_from(t, prev_zone) then
	    if t.contents ~= nil or t.item ~= nil then
		if matched == nil and match_condition(t) then
		    matched = t
		end
	    elseif fallback == nil then
		fallback = t
	    end
	end
    end
    local t = matched or fallback
    if t == nil or not can_exec(f, t) then
	return nil
    end
    return t
end

-- 現在地から実行できる automatic_route を選ぶ。無ければ nil。
-- 近い essential_point が複数ある時は距離が一番近いものを選ぶ
-- (pairs の順は不定なので、選ばないと実行ごとに変わりうる)
function M.select_automatic_route(zone, prev_zone, automatic_routes)
    print("zone/change.select_automatic_route")
    if type(automatic_routes) ~= "table" then
	return nil
    end
    local zone_object = aczone.zone_table[zone]
    if zone_object == nil then
	return nil
    end
    local me = ac_pos.current_pos()
    local best = nil
    for f, entry in pairs(automatic_routes) do
	local fp = zone_object.essential_points[f]
	-- データ不備は、そこだけ飛ばす。他の essential_point の判定は続ける
	if fp == nil then
	    io_chat.errorf("essential_points not found: %s", f)
	elseif fp.x == nil then
	    io_chat.errorf("essential_points illegal format: %s", f)
	else
	    local d, dx, dy = near_args(fp)
	    if control.debug then
		io_chat.print(f, "fp:", fp, "near_dist:", d,
			      "near_dist_x,y:", dx, dy)
	    end
	    if ac_pos.is_near(fp, d, dx, dy) then
		local t = pick_route(f, entry, prev_zone)
		if t ~= nil then
		    local dist = ac_pos.distance(me, fp)
		    if best == nil or dist < best.dist then
			best = { point = f, route = t.route, dist = dist }
		    end
		end
	    end
	end
    end
    return best
end

function M.invoke_automatic_route(zone, sel)
    local zone_object = aczone.zone_table[zone]
    io_chat.printf("移動 %s => %s", sel.point, sel.route)
    pull.base_pos = nil
    ac_move.auto_move_to(zone, {sel.route}, zone_object.routes)
end

-- ゾーンイン完了後、座標と status が落ち着くまでの待ち
local SETTLE_SEC = 2
-- その後、自分で動き出していないかを確かめる時間
local MOVE_CHECK_SEC = 3
-- 同じゾーン内のワープ (WP など) では 0x011 が飛ばない (実機で確認済み)。
-- 待つ相手がいないので時間で待つしかない。ワープ直後はギミックに触れず、
-- 触りに行く処理が失敗するので、ゾーン移動側と揃う位まで長く取る
local WARP_SETTLE_SEC = 5
local WARP_MOVE_CHECK_SEC = 5

-- wait_zone_in: ゾーンイン完了 (outgoing 0x011) を待つか。
--   ゾーン移動は待つ。同じゾーン内のワープは 0x011 が来ないので待たない
function M.automatic_routes_handler(zone, prev_zone, is_login, automatic_routes,
				    wait_zone_in)
    print("zone/change.automatic_routes_handler", zone)
    -- 起動しなかった理由はチャットに出す (ログに残す)。以前は print (コンソール)
    -- だけで、自動ルートが動かない時に理由がログから分からなかった
    local function skip(reason)
	io_chat.infof("自動ルート: 起動しない (%s) zone=%d", reason, zone)
    end
    local started_at = os.time()
    -- 起動の世代を進める。判定の前に何秒も待つので、待っている間に次の
    -- ゾーン移動やワープが来たら、古い起動は捨てる。
    -- 同じモグハウス出入りが zone change と warp の両方から来る事もある
    M.auto_move_seq = M.auto_move_seq + 1
    local seq = M.auto_move_seq
    local function is_current()
	if seq ~= M.auto_move_seq then
	    skip("新しいゾーン移動・ワープが来た")
	    return false
	end
	return true
    end
    if not control.automove then
	skip("control.automove が off")
	return
    end
    local zone_object = aczone.zone_table[zone]
    if zone_object == nil then
	return
    end
    -- 背景の読み込みが終わる前に走ると、背景が出ないまま操作不能になる事が
    -- ある。クライアントが読み込みを終えた合図 (outgoing 0x011) を待つ
    local settle_sec = SETTLE_SEC
    local move_check_sec = MOVE_CHECK_SEC
    if wait_zone_in then
	-- 待っている間はワープ検出を止める (warp_handler)
	M.zone_in_wait_seq = seq
	local done = zonein.wait_done(started_at, is_current)
	if M.zone_in_wait_seq == seq then
	    M.zone_in_wait_seq = nil
	end
	-- 時間切れも、新しいゾーン移動での中断も、待った側は何もしない
	if not done then
	    skip("ゾーンイン完了を待てなかった")
	    return
	end
    else
	settle_sec = WARP_SETTLE_SEC
	move_check_sec = WARP_MOVE_CHECK_SEC
    end
    -- 完了直後は座標も status も落ち着いていないので、少し待ってから見る
    runner.wait(settle_sec)
    if not is_current() then return end
    local player = windower.ffxi.get_player()
    if player == nil or player.status == pstatus.DEAD then
	skip("status="..tostring(player and player.status))
	return
    end
    local pos = ac_pos.current_pos()
    -- 座標が取れない間は、どこにいるか分からない。モグハウスにいる事も
    -- 分からないので、判定せずに見送る
    if pos == nil then
	skip("座標が取れない")
	return
    end
    if is_login and aczone.in_moghouse(zone, pos) then
	io_chat.print("ログインしてすぐのモグハウスは自動移動オフ")
	return
    end
    -- さらに待って、その間に動いていない事を確かめる
    runner.wait(move_check_sec)
    if not is_current() then return end
    if not ac_pos.is_near(pos, 0.5) then
	skip("動いている")
	return
    end
    if ac_move.auto then
	skip("移動中 (ac_move.auto)")
	return
    end
    local sel = M.select_automatic_route(zone, prev_zone, automatic_routes)
    if sel ~= nil then
	M.invoke_automatic_route(zone, sel)
    else
	local names = contents.name_table[contents.type]
	skip(string.format("位置か条件 (contents=%s) に合うルートが無い",
			   names ~= nil and names[1] or tostring(contents.type)))
    end
end

function M.automatic_trust_handler(zone, prev_zone, automatic_trust)
    io_chat.print("automatic_trust")
    local zone_object = aczone.zone_table[zone]
    if zone_object == nil then
	return
    end
    -- 自動ルートの移動 (レーンの "move") が終わるのを待ってから唱える。
    -- 移動中に唱えると失敗する。以前は auto_move_to が移動を終えるまで
    -- 戻らなかったので、この順序は呼び出しの並びだけで守られていた。
    -- 中断可のジョブなので、唱えている間も戦闘は止めない
    runner.start_wait("trust", function()
	runner.wait(3)
	for i, f in pairs(automatic_trust) do
	    -- 6 人そろっていると唱えても失敗して 7 秒無駄になる (issue #4)。
	    -- 呼んだフェイスで埋まる事もあるので 1 体ごとに数える。
	    -- 別エリアのメンバーも枠を使うので、mob の有無は見ない
	    local party = windower.ffxi.get_party()
	    local count = 0
	    for j = 0, 5 do
		if party ~= nil and party["p"..j] ~= nil then
		    count = count + 1
		end
	    end
	    if count >= 6 then
		io_chat.print("automatic_trust: パーティが 6 人なので呼ばない")
		break
	    end
	    io_chat.print("automatic_trust:".. f)
	    local c = string.format('input /ma %s <me>', f)
	    command.send(c)
	    task.hold(7)  -- 唱えている間、task に次を送らせない
	    runner.wait(7)
	end
    end, nil, 300)
end

function M.zone_out_handler(zone)
    -- zone out の処理
    if zone == nil then
	return
    end
    local zone_out_object = aczone.zone_table[zone]
    if zone_out_object ~= nil then
	local zone_out = zone_out_object.zone_out
	if zone_out ~= nil then
	    print("zone_out:", zone)
	    zone_out()
	end
    end
    if M.incoming_text_listener_id ~= nil then
	incoming_text.remove_listener(M.incoming_text_listener_id)
	M.incoming_text_listener_id = nil
    end
    contents.zone_out()
end

function M.zone_in_handler(zone, prev_zone, is_login)
    -- zone in の処理
    M.current_zone = zone
    local zone_object = aczone.zone_table[zone]
    if zone_object ~= nil then
	local zone_in = zone_object.zone_in
	local incoming_text_listener = zone_object.incoming_text_listener
	if zone_in ~= nil then
	    print("zone_in:", zone)
	    zone_in()
	end
	if incoming_text_listener ~= nil then
	    M.incoming_text_listener_id = incoming_text.add_listener("", incoming_text_listener)
	end
	local automatic_routes = zone_object.automatic_routes
	if automatic_routes ~= nil then
	    M.automatic_routes_handler(zone, prev_zone, is_login,
				       automatic_routes, true)
	end
	if iam_leader() then
	    local automatic_trust = zone_object.automatic_trust
	    if automatic_trust ~= nil then
		io_chat.set_next_color(6)
		io_chat.print("automatic_trust", automatic_trust);
		M.automatic_trust_handler(zone, prev_zone, automatic_trust)
	    end
	end
    end
end

function M.zone_change_handler(zone, prev_zone)
    -- zone 毎の処理
    print("zone/change zone_change_handler: "..zone.." <= "..tostring(prev_zone))
    ac_stat.init()
    task.all_clear()
    pull.base_pos = nil
    reset_role_move()
    -- windower はログイン直後に prev_zone == zone を返す。同じゾーン内の
    -- 遷移 (モグハウス) でも同じ値になるので、zone_in 済みかどうかで区別する
    local is_login = (prev_zone == nil or prev_zone == zone)
	and M.current_zone ~= zone
    if is_login then
	prev_zone = nil  -- 前のゾーンは無い
    end
    -- zone out の処理。zone_in を実行したゾーンとペアで呼ぶ。
    -- ログイン直後は前のキャラのゾーンなので走らせない
    if not is_login then
	M.zone_out_handler(M.current_zone)
    end
    -- zone in の処理
    M.current_zone = zone
    local zone_object = aczone.zone_table[zone]
    if zone_object ~= nil then
	M.zone_in_handler(zone, prev_zone, is_login)
	local change_handler = zone_object.zone_change_handler
	if change_handler ~= nil then
	    print("zone_change_handler found")
	    change_handler(zone, prev_zone)
	end
    end
end

function M.warp_handler_tick()
    -- print("M.warp_handler_tick()")
    local zone = windower.ffxi.get_info().zone
    local pos = ac_pos.current_pos()
    if zone == nil or pos == nil then
	return
    end
    -- print("M.warp_handler_tick", zone,  ac_pos.distance(pos, M.prev_pos))
    if M.prev_zone == zone and M.prev_pos ~= nil then
	local dist = ac_pos.distance(pos, M.prev_pos)
	-- print("dist:", dist)
	-- 東アドゥリンWP、レンタル<=>競売が 36.8
	if  dist > 32 then
	    M.warp_handler(zone, pos, M.prev_pos, dist)
	end
    end
    M.prev_zone = zone
    M.prev_pos = pos
end

-- 同じ zone でワープした時。WP や AMANトローブ。
-- warp_handler_tick が M.prev_zone == zone の時だけ呼ぶので、
-- warp_out と warp_in は必ず同じゾーンのものになる
function M.warp_handler(zone, pos, prev_pos, dist)
    print("zone/change:warp " .. zone .. ":" .. pos_str(pos) .. " << " ..
	  pos_str(prev_pos) .. " dist:" ..  math.round(dist, 2))
    -- モグハウスの出入りは zone change と、読み込み中の座標の跳びによる
    -- warp の両方で来る。warp 側が起動すると、0x011 を待っている zone change
    -- 側の起動を捨てた上で、読み込み中に座標を見て自動移動を見送る事がある
    if M.zone_in_wait_seq ~= nil then
	print("zone/change: ゾーンイン待ち中なのでワープとして扱わない")
	return
    end
    task.all_clear()
    reset_role_move()
    local zone_object = aczone.zone_table[zone]
    if zone_object == nil then
	return
    end
    if zone_object.warp_out ~= nil then
	print("warp_out:", zone)
	zone_object.warp_out()
    end
    if zone_object.warp_in ~= nil then
	zone_object.warp_in()
    end
    local automatic_routes = zone_object.automatic_routes
    if automatic_routes ~= nil then
	-- 同じゾーン内のワープでは 0x011 が飛ばないので待てない。
	-- 判定の前に 10 秒待つので、tick (warp_handler_tick) から直接呼ぶと
	-- その間 tick が止まる。ゾーン移動側と同じく tick の外で動かす
	coroutine.schedule(function()
	    runner.run_protected("warp_route", function()
		M.automatic_routes_handler(zone, zone, false, automatic_routes,
					   false)
	    end)
	end, 0)
    end
end

return M
