local M = {}

-- アタッチメントの (所持品としての) item id。
-- res/items.lua の category="Automaton" (8449〜) と同名の General のアイテム

M.attachment_ids = {}
M.attachment_ids_range_table = {
    { 2238, 2269 }, -- ストロボ -- マナタンクII
    { 2322, 2329 }, -- アチューナー -- スモークスクリーン
    { 2347, 2354 }, -- Ｒ．シールド -- エコノマイザー
    { 2409, 2416 }, -- フレイムホルダー -- Ｖ．チューブII
    { 3307, 3314 }, -- ヒートキャパシター -- ディスラプター
    { 9032, 9045 }, -- ストロボII -- マナタンクIII
    { 9065, 9074 }, -- インヒビターII -- レギュレーター
    { 9131, 9144 }, -- Ｔ．スプリングIV -- マナタンクIV
    { 9229, 9230 }, -- チェインアンプ -- チェインアンプII
    { 9233, 9234 }, -- マナチャネラーII -- Ｏ．ファイバーII
    { 9280, 9280 }, -- ダメージゲージII
    { 9880, 9889 }, -- Ｔ．スプリングV -- トゥルーサイツ
}

for _, ids_range in ipairs (M.attachment_ids_range_table) do
    for i=ids_range[1], ids_range[2] do
	table.insert(M.attachment_ids, i)
    end
end

return M
