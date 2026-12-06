-- luacheck 設定 (Windower4 addon "AC")
--
--   $ luarocks install luacheck
--   $ luacheck .
--
-- Windower4 は Lua 5.1 (LuaJIT) 相当。

std = "lua51+windower"

--------------------------------------------------------------------
-- Windower が提供するグローバル / 標準ライブラリ拡張
--------------------------------------------------------------------
stds.windower = {
    read_globals = {
	windower = { other_fields = true },  -- windower.ffxi.* / windower.packets.* 等
	_libs    = { other_fields = true },
	-- Windower の libs が標準ライブラリに生やす拡張メソッド
	math      = { fields = { "round" } },
	string    = { fields = { "contains", "split" } },
	-- Windower の拡張。sleep は runner.lua だけに許す (下の files["runner.lua"])。
	-- 他では runner.wait を使う。ARCHITECTURE.md §3
	coroutine = { fields = { "schedule" } },
	-- lists/sets/tables/classes を require した時に生えるもの
	"T", "L", "S", "class",
    },
}

--------------------------------------------------------------------
-- AC 自身が意図的に定義するグローバル
--------------------------------------------------------------------
globals = {
    "_addon",  -- addon メタ情報 (AC.lua)
    "__AC",    -- AC 本体への参照 (AC.lua)
}

--------------------------------------------------------------------
-- グローバル関数は定義しない。以前ここにあった legacy_globals (暫定で
-- 許していたグローバル関数の一覧) は、全部 local / M.* にして空にした。
-- ファイルの中だけで使う関数は、ファイルの先頭で local 宣言してある。
-- (実例: is_defensive が job/{BRD,COR,DNC,GEO}.lua で 4 重定義され、
--  最後に require された定義だけが生き残っていた事故があった)
--------------------------------------------------------------------

--------------------------------------------------------------------
-- 警告の取捨選択
--------------------------------------------------------------------
ignore = {
    "212",  -- 未使用の引数 (コールバックシグネチャ都合で多数ある)
    "213",  -- 未使用のループ変数 (for i, v in ipairs() の i など)
    -- 541/542: 中身が空のブロック。このコードでは
    --   ・そのケースは何もしない、と明示する分岐 (status の DEAD/EVENT など)
    --   ・デバッグ表示をコメントアウトして残してある分岐
    -- として意図的に使っているので、警告しない
    "541",  -- 空の do..end
    "542",  -- 中身が空の if 分岐
    "611",  -- 空行の空白
    "612",  -- 行末の空白
    "614",  -- コメント行末の空白
}

max_line_length = false  -- 既存コードに長い行が多い

--------------------------------------------------------------------
-- ディレクトリ個別設定
--------------------------------------------------------------------
files["script/"] = {
    -- WSL から単体実行する CLI スクリプト群。addon とは別プロセス。
    std = "lua51",
    globals = { "usage", "parse_args", "print_color", "array_slice",
		"comp_point", "comp_ambus", "comp_domain",
		"item_match", "own_item_count", "strspacepad",
		"show_item_and_bag", "show_lacking_item",
		"table_union", "table_count", "table_diff",
		"get_ordered_key_array" },
}

files["runner.lua"] = {
    read_globals = { coroutine = { fields = { "sleep", "schedule" } } },
}

files["tests/"] = {
    std = "lua51",
    allow_defined_top = true,
}

exclude_files = {
    "res/**/*.lua",      -- Windower res へのシンボリックリンク
    "findAll/**/*.lua",  -- findAll addon へのシンボリックリンク
    "data/**/*.lua",     -- 生成データ
    "saved/**/*.lua",
}
