# AC の構成

このアドオンをどう組み立てるかの決めごと。まだそうなっていないところは
[TODO.md](TODO.md) に分けた。

開発環境の制約（Lua 5.1、luacheck、パケット定義の場所など）は [CLAUDE.md](CLAUDE.md) にある。

位置を指すときは行番号を書かない。ファイル名と関数名で書く。

---

## 1. ファイルの置き方

**`X.lua` + `X/` を使う。** 親モジュールが `X.lua`、その下位が `X/`。

```
contents.lua + contents/    job.lua + job/       item.lua + item/
zone.lua     + zone/        battle.lua + battle/ role.lua + role/
pull.lua     + pull/        works.lua + works/   utils.lua + utils/
```

この規約は動作実績がある。`init.lua` は使わない（Windower の `package.path` に
`?/init.lua` が入っている保証がない）。

**層（core/ platform/ domain/ …）でのディレクトリ再編はしない。** 検討した結果、
このリポジトリでは割に合わないと判断した:

- 重複解消で実際に消せる行はごくわずかで、そのために全ファイルの require パスを
  書き換えることになる
- 回帰を検出する手段が乏しい。`tests/` は windower に触らないコードしか動かせない
- グローバル関数は、どのディレクトリに移しても 1 つも直らない。価値があるのは
  local 化であって、移動ではない（local 化は済んだ）
- 「新しいジョブを足す」「新しいゾーンを足す」が主な作業なので、ドメインで割れている
  今の形の方が探しやすい

配置が気持ち悪いところ（`ac/` に状態・行為・純関数・静的データ・ファイル永続化が
同居している、`io/` と `incoming/` `outgoing/` で軸が交差している）は事実だが、
それは下記 2〜5 を片付けた後に、必要なら個別に判断する。

---

## 2. 依存の向き

**require は一方向。上位モジュールへの参照を下位に注入しない。**

`contents.AC = M` のような上位の注入、`m.parent = M` の注入ループ、グローバル `__AC` が
これに反している。require グラフは非循環なのに、実行時の呼び出しだけが逆流している。

逆流の実体は「`AC.lua` が持っている業務ロジックを下から呼びたい」なので、そのロジックを
`AC.lua` から出す（下記 4）。出せば普通の下向き require になる。`job.lua` の
`M.parent.need_safety()` のように引数で渡せば済むものは引数にする。

---

## 3. 誰が `coroutine.sleep` してよいか

**これがこのアドオンの一番大きな構造的問題。**

### 何が起きているか

- tick は単一の coroutine で回っている（`AC.lua` の `load` で `coroutine.schedule`）。
  tick の経路で `coroutine.sleep` すると、そのあいだ task・WS・ケアルの判断が全部止まる。
  tick 周期は名目値でしかない
- tick とは別に、addon command・zone change・ipc message のハンドラがそれぞれ自分の
  coroutine で sleep しながら入力を送る。tick の task 送信と排他されていない
- `task.lua` は `os.time()`（1 秒単位）で delay / duration / period を測っている
- 待ちの多くが「状態を見て待つ」ではなく「秒数を決め打ちで待つ」

`pcall` で囲めないのも sleep のせい。Lua 5.1 では pcall（C 関数）の内側から
`coroutine.sleep` の yield ができず `attempt to yield across metamethod/C-call boundary`
になる。

### 判断と実行を分ける

| | 役割 | sleep |
|---|---|---|
| **tick** | 状態を読み、次にやることを決める | **しない**（1 秒以下の待ちがまだ残る）。`runner.run_protected` で毎回動かすので、例外が出ても次の周期から続く |
| **実行レーン**（`runner.lua`） | キャラを操作する処理を、同時に 1 本だけ走らせる | `runner.wait` / `runner.wait_until` でだけ待つ |

キャラを操作する処理 = `/input` の送信、キー、ターゲット、移動、メニュー操作。
FFXI のキャラは一度に 1 つのことしかできないので、レーンも 1 本にする。

- 起動は `runner.start(name, fn, {priority=..., interruptible=...})`。
  優先度は `task.lua` と同じ並び（1 が最優先）
- 走っているものより優先度が高ければ、走っているものを中断して起動する。
  同じか低ければ起動しない（false が返る）。キューには積まない。
  tick が次の周期で判断し直すので、古い要求が後から動くことはない
- 中断は「次に `runner.wait` から戻る時点で、もう再開しない」こと。
  Lua の coroutine は外から殺せないので即時ではない。待ちの途中で止まるので、
  待ちと待ちの間の処理が半分だけ実行されることはない
- メニューやトレードの UI 操作のように途中で止めると UI が残るものは
  `interruptible=false` にする。`ac stop` の `runner.cancel(true)` だけが止められる
- 中断不可のジョブが走っている間、tick は体を動かす処理をしない
  （`runner.exclusive()`。`AC.lua` の `tick_serial`）
- `fn` の中で起きたエラーはレーンが捕まえて表示し、レーンを空ける
- 中断されたジョブは二度と再開しないので、`fn` の末尾の後始末（`run(false)` など）は
  実行されない。そういうものは `opts.on_end` に書く
- 毎 tick 呼び直すもの（売却・トレードなど）は `start` で起動し、拒否されたら
  次の tick に任せる。一度きりの要求（コマンド、テキストへの反応、自動ルート）は
  `start_wait` で空くまで待つ。レーンのジョブの中から `start_wait` すると、
  その場で同期的に実行する

二重起動ガードは、`ac/move` の `M.auto_seq` と `AC.lua` の `tick_running` を消した。
`zone/change` の `is_current()`（ゾーンイン完了待ちの古い起動を捨てる）と
`zone/256_WestAdoulin.lua` の `selljunk_running`（「ここでは売った」の印）は
役目が違うので残す。

### 時刻

秒未満を扱う時刻は `os.clock()` で測る（`battle.lua` で既に使っている）。
`os.time()` は表示と日付用。

### 書き方の規約

- `coroutine.sleep` を直接呼ぶのは `runner.lua` の中だけ。それ以外は `runner.wait`
- 固定秒の待ちより `runner.wait_until(条件, 上限秒)` を使う。条件が分からないうちは
  先に計装して、何が観測できるかを確かめる
- event / addon command のハンドラの中で sleep しない。`runner.start` して抜ける

**移行が済むまでの長時間ブロック（C）の関数は、コメントの 1 行目に最大ブロック時間を書く。**
grep できる形にしておく。

```lua
-- 最大 14 秒ブロックする。tick から直接呼ばない
M.target_by_mob_ex = function(mob)
```

### 現状 C なのに低レイヤに置かれているもの

名前からは即時に見えるが、実際は長時間止まる:

| 関数 | 最大 |
|---|---|
| `io/net.target_by_mob_ex` | 24 秒（`TARGET_RETRY_MAX` × 1.2 秒） |
| `item.use_equip_item` | delay + 4 秒（指輪ワープは delay=10 なので 14 秒） |
| `io/ipc.send_party` | 0.2 秒 × アライアンス人数（最大 18）= 3.6 秒 |
| `item.safes_to_inventory_by_set` / `bags_to_inventory_by_set` | 件数 × 0.5〜1 秒 |
| `ac/move` の 1 ウェイポイント | 60 秒（到達待ちのデッドライン） |
| `zone/change` の自動移動判定 | 11 秒（判定の前の待ち合計） |
| `AC.lua` の売却ループ | 数分 |

`keyboard.push_keys` は通常 0.4 秒 × キー数で B だが、`{"enter", 5}` のように
数値の待ちを混ぜられるので上限がない。呼び出し側が決めることになる。

---

## 4. `AC.lua` に置いてよいもの

**置いてよいのは、windower のイベント登録と起動手続きだけ。**

業務ロジック（NPC トレード、ジャンクの集約・売却・廃棄、ゾーン別の idle 処理）、
tick の中身、サブコマンドの実装は `AC.lua` の外に出す。新設するモジュールと分担は
[TODO.md](TODO.md) に書いた。

### リセットは registry にしない

`M.reset()` を集めて `reset_all()` で片付ける形は取らない。実際のリセットは
5 イベントで内容も順序も違い、スコープ表を持たせると `lifecycle.lua` と同じ知識の
二重持ちになる。

| イベント | リセットするもの |
|---|---|
| load | seed, ws, zone_in, task 3 件 |
| login | seed, equip |
| logout | zone_change, equip, contents の zone_override, party ×2, inspect, battle, prob, buff, task |
| job change | ws, equip, task 3 件 |
| zone change | record ×2, task, control.auto（リーダーのみ）, move.auto, use_* ×3, point_cheer, zone_change_handler, ws, task ×3, control の INIT_VALUES ×4, base_pos |

`lifecycle.lua` に手続きとして明示列挙する。ただし**他モジュールの内部フィールドを
外から `nil` / `{}` に戻すのはやめる**（現状 `AC.lua` の logout がやっている）。
各モジュールが自分の初期化関数を公開し、`lifecycle.lua` はそれを呼ぶ。

---

## 5. モジュールの共通フック

`contents.lua` / `zone.lua` / `job.lua` / `battle.lua` / `pull.lua` / `works.lua` が、
それぞれ違う規約で下位モジュールを束ねている。

| | 登録 | parent 注入 | init 呼び出し | tick 委譲 |
|---|---|---|---|---|
| `contents.lua` | `contents_table` | あり | なし | あり |
| `zone.lua` | `zone_table` | あり | `m.init(M)` | あり |
| `job.lua` | `job_table` | あり | なし | あり |
| `battle.lua` `pull.lua` | dispatch table | あり | なし | あり |
| `works.lua` | 直プロパティ | なし | なし | なし |
| `role.lua` | していない | — | — | 空 |

### 手本は `contents.lua`

`contents.lua` の `apply` / `refresh` / `set_zone_override` が一番よくできている。

- `contents_in` / `contents_out` で enter / leave
- `contents_set` は `ac cont <name>` で指定された時に、変化が無くても呼ぶ
- 有効な間だけ `incoming_text_handler` を登録し、抜ける時に外す
- ユーザ指定（`user_type`）とゾーン由来の上書き（`zone_override`）を分けて持ち、
  実効値は `refresh()` が決める

### 揃える先のフック名

```lua
M.init(ctx)     -- 登録時に 1 回
M.enter()       -- 有効化   (contents_in / zone_in)
M.leave()       -- 無効化   (contents_out / zone_out)
M.tick(player)  -- 有効な間、毎 tick
M.listeners     -- enter 中だけ自動で付け外しされるリスナ表
```

リスナ登録簿は 1 つにする。`event.lua` の「今後、イベントリスナーはここに集約する」
というコメントの通りにする。

---

## 6. データとロジックの分離

**データ定義のファイルに副作用を持たせない。** ID 表・座標データに、購読・着替え・
状態機械を持たせない。逆に、ロジック側にアイテム ID や NPC 名を直書きしない。

### 装備セット

形式が 2 系統あり、互いに変換されない。

- **item_id の優先順ツリー** — `job/*.attack_equip`。`ac/equip.equip_item_by_priority_tree` が使う
- **装備位置のスナップショット** — `ac/equip` の `equip_set` / `equip_set_bank`。
  脱衣攻撃対策で「今の装備をそのまま戻す」ためのもの

前者は 1 箇所に集める。後者は脱衣対策専用だと明記する。

### ルートデータの語彙

`zone/*.lua` の `M.routes` は要素配列。1 要素は座標か、`a="..."` のアクションか、副作用。

- 座標: `x` `y` `z` `d`（ゆらぎ半径）`desc`
- `{}`（空テーブル）= オートラン
- `a="..."`: `f8touch` `touch` `mount` `dismount` `enter` `opendoor` `f8` `esc` `wait`
  `up` `down` `tab` `insne` `sneak` `invisi` `invisi_cancel` `rmstatus` `faith`
- 副作用: `auto` `target` `t` `keys` `puller` `enemy_filter` `enemy_range`
  `faith`/`faith_list` `show` `stop` `route`

アクション名の定義は 1 箇所に置き、未知の名前は警告する。

`automatic_routes` のエントリは `route` 単体かその配列。条件は
`contents` / `item` / `zone_from`（正=そこから来た時のみ、負=そこから来た時は無効）/
`leader_only` / `need_level` / `disabled`。条件付きの一致を条件なしより優先する
（`zone/change.pick_route`）。

---

## 7. 命名と記法

- ファイル名・関数名・フィールド名は snake_case。`setRoleWS1` / `destTable` のような
  camelCase を新しく作らない
- `require` の別名はモジュール名と一致させる。`acitem` / `aczone` / `actask` / `acmob` の
  `ac` 接頭辞は付けない
- **グローバル関数を定義しない。** ファイルの中だけで使う関数は `local` にする。
  定義より前で使うなら、ファイルの先頭で `local 名前` と宣言しておく。
  `is_defensive` が `job/{BRD,COR,DNC,GEO}.lua` で 4 重定義され、最後に require された
  定義だけが生き残っていた事故がある。luacheck が「non-standard global」を出したら直す

---

## 8. やらないと決めたこと

`io/chat.lua` と `io/console.lua` は**統合しない**。`io/console` はアドオン本体から
一度も呼ばれておらず、利用者は `tests/` と別プロセスの `script/findall.lua` だけ。
わずかな重複を消すために、本体の出力経路をテスト専用モジュールと結合させる必要はない。

「tick 毎の `get_player()` / `get_mob_by_target()` を 1 箇所にキャッシュする」
（`botsh/state.lua` がその書きかけ）も**しない**。`AC.lua` は既に `player` / `me` を
引数で明示的に渡していて、キャッシュはそれを暗黙の共有テーブルに戻す方向になる。
その上 sleep をあちこちでまたぐので、キャッシュした `target` や `me` は
sleep の後には嘘になる。

ディレクトリの層別再編（1）とリセットの registry 化（4）も同じく取らない。

---

## 9. 検証

```
$ ~/.luarocks/bin/luacheck .        # errors 0 を保つ
$ cd tests && lua run.lua           # failed 0 を保つ
```

`tests/run.lua` の skip リストが、そのまま「単体テストできないコード」の境界になっている。
`windower.*` を呼ぶものは WSL の lua では動かない。今テストが書けているのは
`utils/*` `io/console` `task` `prob` `ac/data` `item/junk` のような、
windower に触らない部分だけ。

ゲーム内では最低限これを通す:

- `ac start` / `ac stop`（リーダー / フォロワー両方）
- 戦闘 1 周
- `ac move` と自動移動でのゾーン遷移
- モグガーデンと西 / 東アドゥリンでの売却
- サポ無しでの `ac start`
