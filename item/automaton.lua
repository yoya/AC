local M = {}

-- アタッチメントの (所持品としての) item id。
-- res/items.lua の category="Automaton" (8449〜) と同名の General のアイテム
M.attachment_ids = {}
-- 2238:ストロボ -- 2269:マナタンクII
for i=2238,2269 do table.insert(M.attachment_ids, i) end
-- 2322:アチューナー -- 2329:スモークスクリーン
for i=2322,2329 do table.insert(M.attachment_ids, i) end
-- 2347:Ｒ．シールド -- 2354:エコノマイザー
for i=2347,2354 do table.insert(M.attachment_ids, i) end
-- 2409:フレイムホルダー -- 2416:Ｖ．チューブII
for i=2409,2416 do table.insert(M.attachment_ids, i) end
-- 3307:ヒートキャパシター -- 3314:ディスラプター
for i=3307,3314 do table.insert(M.attachment_ids, i) end
-- 9032:ストロボII -- 9045:マナタンクIII
for i=9032,9045 do table.insert(M.attachment_ids, i) end
-- 9065:インヒビターII -- 9074:レギュレーター
for i=9065,9074 do table.insert(M.attachment_ids, i) end
-- 9131:Ｔ．スプリングIV -- 9144:マナタンクIV
for i=9131,9144 do table.insert(M.attachment_ids, i) end
-- 9229:チェインアンプ -- 9230:チェインアンプII
for i=9229,9230 do table.insert(M.attachment_ids, i) end
-- 9233:マナチャネラーII -- 9234:Ｏ．ファイバーII
for i=9233,9234 do table.insert(M.attachment_ids, i) end
-- 9280:ダメージゲージII
table.insert(M.attachment_ids, 9280)
-- 9880:Ｔ．スプリングV -- 9889:トゥルーサイツ
for i=9880,9889 do table.insert(M.attachment_ids, i) end

return M
