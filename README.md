# AccountCluster

Windower addon 。
複垢での操作を減らすサポート処理。

- https://pwiki.awm.jp/~yoya/?Windower/Addons/AC

構成の決めごとは [ARCHITECTURE.md](ARCHITECTURE.md)。

# 制限事項

- `ac garden return`（`west` / `east` も同じ）は、ときどき「モーグリの応答が
  ありません」で失敗する。まれに会話（イベント）が開いたまま固まり、
  以後一切操作できなくなる。その時はクライアントを終了するしかない。
  失敗した時は会話を閉じて戻るようにしたが、固まる場合は直っていない。
  原因の調べは [TODO.md](TODO.md) の「実バグ・既知の穴」

# settings

## Windower

- Windower/autoload/autoload.txt (Windower 初期画面でも設定可能)

```
load Sandbox;
lua load autojoin;
lua load findAll;
```

- Windower/scripts/init.txt
```
lua load AC
lua load WC
lua load sparks
```

- WC (ウィンドウ切り替え。もとは AC の `ac focus`)
  - https://github.com/yoya/WC

- sparks
  - https://github.com/sethmccauley/Addons/tree/master/sparks

## WSL2 Lua

WSL2 から Lua でアクセスする script を使う為の準備

```
$ sudo apt-get install lua-lfs
$ sudo apt-get install lua-cjson
$ sudo apt-get install lua-socket  # 予定
```

# findall / res

script/findall.lua で item データを取得するのに、
findAll と res フォルダとへのシンボリックリンクが必要。

例 (WSL)
```
$ ln -s /mnt/c/Program\ Files\ \(x86\)/Windower\ Dev/res res
$ ln -s /mnt/c/Program\ Files\ \(x86\)/Windower\ Dev/addons/findAll  findAll
```
