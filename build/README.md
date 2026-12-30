# ビルド

Linux から llvm-mingw 20251216 (UCRT) で Windows 用にクロスビルドした。ここにあるのは、そのとき使った設定の控え。**一発で動くスクリプトではない。** 作業フォルダを `/work` とした書き方なので、場所は自分の環境に合わせて直して。

## 元のソース

| 部品 | コミット | 当てる patch |
|---|---|---|
| [qemu-reims-vgpu](https://github.com/steelbrain/qemu-reims-vgpu) | `7747a17a7e39b273985efc0d8038f3c56d4a2ec4` | `rootstock-windows.patch` |
| [rootstock](https://github.com/steelbrain/rootstock) (新) | `dc875142ec061e4c103a70b62fce29811a8bf337` | `rootstock-monitor.patch` |
| [rootstock](https://github.com/steelbrain/rootstock) (旧) | `45659767e7d1f858ac602963c2e47a41063af0a8` | `rootstock-monitor-old.patch` |
| [reims-vgpu](https://github.com/steelbrain/reims-vgpu) | `383581f` | なし |

ツールは最初の起動で新旧の Rootstock を比べて、新しい方が遅ければ旧を使う。だから両方要る。

## 順番

1. `engine/reims-env.sh` を読み込んで `engine/reims-build.sh` で reims-vgpu を静的ライブラリにする。`engine/reims-vgpu.pc` で QEMU から見つかるようにする
2. QEMU に patch を当てて、`engine/crossl.txt` と `engine/qemu-configure.txt` の設定で作る
3. Rootstock に patch を当てて、元の手順で `rootstock.bin` を作る

Rust の `CC` は `x86_64-w64-mingw32-gcc` の名前で指定する。そうしないと SDL3 が windres を見つけられずに失敗する。

## フォルダ

- `engine/`: QEMU と reims-vgpu のビルド設定。`boot.sh` は空のディスクでファームウェアまで起動する確認
- `accelerator/`: Windows 用アクセラレータの作成と試験。`win.tmpl` と `gen.py` から `rootstock-windows.c` を作る。`fake.c` は Wine で試すための偽の WinHvPlatform.dll
- `compare/`: 新旧を比べる小さい Linux の設定と、最初に動くプログラム。カーネルは Ubuntu の linux-source-6.8.0 (6.8.0-163.163)
