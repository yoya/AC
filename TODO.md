# TODO

[ARCHITECTURE.md](ARCHITECTURE.md) の決めごとに対して、まだそうなっていないところ。

位置は行番号で書かない。ファイル名と関数名で書く（行番号はすぐ腐る）。

---

## 手をつける順序

上ほど独立していて、単独でコミットでき、途中で止めても動く。

1. **実バグ** — 1 行〜数行で直り、回帰リスクがほぼない。目的ごとにコミットを分ける
2. **`event.lua` と `incoming/text.lua` の統合** — 2 ファイル → 1 ファイル
3. **`AC.lua` の分割** — 新規ファイルなので既存を壊さない
4. **逆参照の除去** — 3 が終われば `.AC` / `.parent` / `__AC` は引数渡しに置き換えられる
5. **tick と実行レーンの分離** — 下の「sleep とガード」の段階 1〜5。他より優先する
6. ~~**グローバル関数の local 化**~~ 済み。`.luacheckrc` の `legacy_globals` を消した
7. **重複の統合**

---

## 実バグ・既知の穴

- **`ac garden return` が失敗し、まれにイベント中のまま固まる**（README の制限事項）。
  `AC.lua` の `cmd_garden`。「どうしたクポ」を待つ間に応答が無く、会話だけ開く。
  - 今回の runner の変更より前（11/4〜11/6 のログ）から、`dest: mog` の 2〜3 割で
    「モーグリの応答がありません」が出ていた。その頃は 5 秒を少し過ぎて応答が出ていた
  - 2026-12-06 の Opasan / Upachan は最後まで応答が出ず、「イベント中は使用できません」
    のまま操作できなくなった。同じ流れで Paupa は成功している
  - 待ちを 10 秒にし、失敗したら status=EVENT の間 escape で閉じるようにした
    （`6f9da80`）。失敗時に status / `<t>` / 距離を出すので、次に起きたらその行から追う
  - 固まって escape も効かない場合があり、それは直っていない
- `contents_out` を実装しているモジュールが 1 つもない。`apply()` に分岐だけある
- `contents/synergy.lua` と `contents/trove.lua` の `M.zone_in` はどこからも呼ばれない
  （`contents.zone_out()` はあるが対になる `zone_in` がない）
- `npc_action_handlers` だけが現在の contents と無関係に全 contents を走査する。
  Trove のハンドラが Synergy 中でも発火する
- `role.lua` はどこからも require されていない。`role/` には呼ばれ方が真逆の 2 種類が
  同居している（`AC.lua` から直接呼ばれる `tick_idle` の Leader/Follower と、
  job から呼ばれる `main_tick`/`sub_tick` の Melee/Healer/Sorcerer）
- `pull.tick()` はどこからも呼ばれない。釣りの実体は `role/Leader.tick_idle` にある。
  `pull.lua` は `base_pos` の置き場としてのみ生きている
- ジョブ分類が `role.lua` / `job.lua` / `role/Sorcerer.lua` に三重定義され、内容も
  食い違っている（tank に DNC が居たり MNK が居たり）
- `battle.lua` は右指だけ独自に ID 直書きで付け替えていて、`attack_equip` に
  `right_ring` を持つジョブでは直後に上書きされる
- 参照ゼロの装備セット: `ac/equip.city_equip`、`ac/equip.walk_equip`
- **アクションの解釈が 2 箇所に割れている。** `ac/move.move_to_action` は移動前に効く系、
  `_auto_move_to` 内のインラインは移動後に効く系。どちらも `if p.a == "..." then` の
  連鎖で、`elseif` ですらないので全部評価される。**未知の名前は黙って無視される**
  （`f8toucb` という綴り違いが検出されずに残っていた）

---

## 依存の逆流を消す

`AC.lua` が下位モジュールに自分を注入している（`contents.AC` / `ac_move.AC` /
`io_ipc.AC` / `aczone.AC`）。`contents.lua` `zone.lua` `job.lua` `battle.lua` `pull.lua`
は下位に `m.parent = M` を注入している。さらにグローバル `__AC` があり、`zone/` の
10 ファイルほどが `__AC.contents` で読んでいる。

実行時の逆流の例:

```
contents/garden.lua      → M.parent.AC.idle_function_sell_junk_items(mob)
zone/256_WestAdoulin.lua → M.parent.AC.idle_function_sell_junk_items(mob)
io/ipc.lua               → M.AC.start() / M.AC.addon_command_handler()
zone/203_ClstFrost.lua   → __AC.contents.trial.bc_route
```

`AC.lua` の分割が終われば下向き require に直せる。引数で渡せば済むものは引数にする。

---

## `AC.lua` の分割

新設するのは以下。`X.lua` + `X/` 規約に従う。

```
loop.lua        tick / tick_serial / 再入ガード
lifecycle.lua   load / login / logout / job change / zone change の手続き
commands.lua    サブコマンドのディスパッチテーブルと help 生成
commands/       サブコマンドの実装（既存の command.lua は send のラッパなので名前を分ける）
vendor.lua      ジャンクの集約・売却・廃棄
trade.lua       NPC トレード
```

`commands.lua` は `addon_command_handler` の if-elseif をテーブルに置き換える。
1 エントリ = `{ names = {...}, help = "...", run = function(args) end }`。
help は今ハンドラ内に散っている文字列から自動生成する。

キーバインドの送信もデータとして分離する。

---

## sleep とガード（tick と実行レーンの分離）

方針は ARCHITECTURE.md §3。段階ごとにコミットし、実機で確認してから次へ進む。

1. ~~**`runner.lua` を作る**~~ 済み。実機確認の結果、レーンの中から Windower の
   `coroutine.sleep` を呼ぶと userdata 1 つが `coroutine.resume` まで yield してくる
   （秒数は渡らない）ので、レーンが代わりに寝ることはできない。そこで
   `coroutine.sleep` を全部 `runner.wait` に置き換えた（レーンの外ではただの sleep）。
   `os.clock` は壁時計で進むことも確認した
2. **tick の経路から sleep を抜く** — 一部済み。`ac tick stat` で実測し、長く
   止めていた `prob.send_command_prob`（最大 8 秒）と `ws.exec`（2 秒）の sleep を
   外して task の duration に任せた。tick 1 回の最大は 5〜9 秒 → 1.4 秒以下。
   残りは下の表の 1 秒以下のもの。これもレーンに移せたら tick を pcall で包み、
   `tick_running` / `TICK_STUCK_SEC` を消す。
   sleep が偶然守っていたことは、外すと表に出る。今回出たのは
   「詠唱中に動く」「古い WS 要求で撃つ」「WS 直後の魔法」「/attack の連打」で、
   どれも状態を見る形で直した（`task.busy`、`ws.exec` の TP 確認、
   `ac_target.send_attack`）
3. **`task.lua` を `os.clock` にする** — os.clock 化は済み。残りは duration を、
   0x028 の詠唱完了 / 中断で早く終われるようにすること
   （`task.on_magic_start` / `on_magic_interrupted` が既にある）
4. **移動・自動ルート・addon command をレーンに載せる** — ほぼ済み。
   レーンに載せたもの: 自動移動 ("move")、売却 ("sell")、NPC トレード ("trade")、
   npc_action_handler、garden / wanted / ワークスの長い分岐、キャラを操作して
   待つサブコマンド (`AC.lua` の `LANE_COMMANDS`)。中断不可のジョブの間、tick は
   体を動かさない (`runner.exclusive`)。一度きりの要求は `runner.start_wait` で
   レーンが空くのを待つ。
   event のハンドラも、入力を送るもの (自動フェイス召喚、ipc の指輪ワープ、
   後ろに下がる反応、redeem のユニティ交換) は載せた。tick は
   `runner.run_protected` で守るようにした (pcall の代わり)。
   残り: `contents/synergy` のテキストハンドラ (実機で試せていない)。
   tick に残る 0.3 秒以下の待ち (`ac/target.want`、`role/Follower` の
   `<bt>` 待ちと追従ステップ、`role/Leader` の停止前)
5. **残りの固定 sleep を観測ベースにする** — synergy / garden / patrol など。
   1 つずつ計装してから置き換える

### tick の経路で sleep しているもの（段階 2 の対象。`prob` と `ws.exec` は済み）

| 場所 | 待ち |
|---|---|
| `ws.exec` | 2 秒 |
| `ac/equip` の装備送信後 | 1 秒（`job/COR.lua` がこれを当てにしている） |
| `ac/target` の inject 後 | `INJECT_WAIT_SEC` |
| `role/Healer` | 2 秒 |
| `job/BRD` のピアニッシモ | 2 秒 |
| `prob` | t 秒 |
| `role/Follower` の追従ステップ / `<bt>` 待ち | ステップ時間 / 0.3 秒 |
| `role/Leader` の停止 / `io/net.target_by_mob_ex` | 0.2 秒 / 最大 14 秒 |
| `battle.lua` のロックオン後退 | 0.2 + 0.5 秒 |
| `io/ipc.send_party` | 0.2 秒 × 人数 |
| `AC.lua` の `idle_function`（トレード・売却） | 数分 |

### 置き換える二重起動ガード（段階 2・4）

| 場所 | 今の手法 |
|---|---|
| `AC.lua` の tick | `tick_running` + `TICK_STUCK_SEC`（働いていない。逐次ループなので到達しない）。tick の pcall 化で消す |
| `ac/move.lua` | ~~`M.auto_seq` 世代番号~~ 消した。`M.auto` は「移動中か」の表示として残す |
| `zone/change.lua` | `M.auto_move_seq` + `is_current()`。レーンに入る前の待ち (ゾーンイン完了待ち) の古い起動を捨てるもので、レーンとは別の役目なので残す |
| `zone/256_WestAdoulin.lua` | `selljunk_running`。二重起動ガードではなく「ここでは売った」の印なので残す |

---

## 共通フックの統一

- フック名を `init` / `enter` / `leave` / `tick` / `listeners` に揃える
- `if x.f ~= nil then x.f(...) end` が `job/*.lua` から `role/Melee` `role/Healer`
  `role/Sorcerer` を呼ぶところで多数コピーされている。`utils` に「あれば呼ぶ」
  1 関数を置いて潰す。registry は作らない
- `event.lua` と `incoming/text.lua` が同じ構造のリスナ登録簿を 2 つ持っている
  （`add_listener` / `remove_listener` / `show_listener` / `caller_info` 保持まで同型）。
  キーワード一致は「フィルタ付き購読」として一般化して 1 つにする

---

## データとロジックの分離

データ定義に副作用が入っているもの:

- `item/junk.lua` — 大きな ID 表なのに、末尾で `char update` を購読して
  `JunkItems` / `SellItemIdSet` / `JunkItemIdSet` を実行時に書き換える
- `zone/256_WestAdoulin.lua` — 座標データのはずが、着替え（カウンセラーガーブ）と
  売却の状態機械を持つ
- `zone/203_ClstFrost.lua` ほか 6 ファイル — `M.init()` で
  `__AC.contents.trial.bc_route` を自分の routes に代入する
- `contents/trial.lua` — contents 側にゾーン座標がある

ロジックに埋まっている定数:

| 場所 | 中身 |
|---|---|
| `AC.lua` | シルト / ビーズ / フェイス手引書の ID、moolah / insne の表、NPC 名、ゾーン ID |
| `battle.lua` | シュネデックリング 27590（`ac/equip` にも同じ ID がある） |
| `job.lua` | 食事名、リング名のコマンド文字列 |
| `ac/move.lua` | スニーク / インビジ / マウントのコマンド文字列、インビジのバフ ID 69 |
| `role/Leader.lua` と `mob.lua` | 敵名リスト。3 件重複している |

装備セットは `attack_equip` 系を 1 箇所に集める（今は 6 箇所に分散）。

---

## グローバル関数の local 化

済み。72 個のうち、他のファイルから使っていたのは 2 個だけ (`mob.is_mob_linked`、
`contents/synergy.target_and_lockon`) で、モジュールから渡すようにした。どこからも
使われていない 8 個は `M.名前` にして残した (消すかは別に判断する)。

---

## 重複の統合

- 距離計算 4 実装
- 指輪ワープ 2 実装
- アライアンス走査 4 箇所
- `ac/move.turn_to_front` と `ac/move.look_forward`（1 バイトも違わない）
- equip bank 取り出し 2 箇所
