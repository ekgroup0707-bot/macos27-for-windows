# macos27 for windows

Windows の PC で macOS 27 (arm64版) を仮想マシンとして動かすためのツール。arm64 の命令を x86 の命令に翻訳する [Rootstock](https://github.com/steelbrain/rootstock) を Windows で動くようにして、[reims-vgpu](https://github.com/steelbrain/reims-vgpu) と組み合わせている。

> English: scripts and patches that run the arm64 build of macOS 27 in a VM on an x86 Windows PC. It adds a Windows Hypervisor Platform backend for the Rootstock translator to QEMU, on top of steelbrain's reims-vgpu. Confirmed on one PC so far (Ryzen 5 3501U / Vega 8). Messages and docs are in Japanese.

**実験段階のツール。** 開発元は、Rootstock にはまれに macOS やアプリが落ちたり、間違ったデータを保存したりする不具合があると書いている。大事なファイルはVMの外にも置いて。

## 動作の状況

| CPU | GPU | メモリ | 状態 |
|---|---|---|---|
| AMD Ryzen 5 3501U | Radeon Vega 8 | 14.9GB | macOS 27 の起動とネット接続を確認 |
| 第11世代 Core i5 (Tiger Lake) | Iris Xe | 8GB | 対応を入れたけど、実機では未確認 |

ほかの構成は試していない。

## 必要なもの

- 64bit の Windows 10 か 11
- 空きディスク 60GB
- メモリ 16GB を推奨。8GB だと足りない分にディスクを使うので、かなりきつい
- 新しいGPUドライバ。Vega 8 では 31.0.12027.9001 (2023年3月) だと起動直後に落ちたので、この版ならツールが止める

## 使い方

1. [Releases](../../releases) から zip を落として展開する。緑の「Code」ボタンの zip はソースだけなので動かない
2. `Fast-macOS27.cmd` をダブルクリックする
3. 「Windows ハイパーバイザー プラットフォーム」がオフなら、聞いてからオンにする。PCを再起動して、もう一度開く
4. 確認が全部通ると、Apple から macOS 27 をダウンロードする (約25GB)。VMができたら起動する

Releases の zip の exe には署名が無いので、Windows の警告が出ることがある。

| ファイル | やること |
|---|---|
| `Fast-macOS27.cmd` | 速い翻訳エンジンで起動 |
| `Fast-macOS27-Fullscreen.cmd` | 最初から全画面で起動 |
| `Fast-macOS27.cmd test` | 確認だけ。macOS は起動しない |
| `Fast-macOS27.cmd start -Memory 8` | VMのメモリを手で決める (普段は自動) |
| `Start-macOS27.cmd` | reims-vgpu のいつものエンジンで起動 |
| `Report.cmd` | 動かないときの記録を集める |
| `iPad-Remote.cmd` | iPad から macOS を見て操作する (下を見て)。`iPad-Remote.cmd off` で止める |
| `iPad-On.cmd` / `iPad-Off.cmd` | VMの画面を2つにする / 1つに戻す。2つ目の窓は [spacedesk](https://www.spacedesk.net/) などで iPad に置ける (実機では未確認) |

全画面の切り替えは `Ctrl+Alt+Enter`、Windows のキー操作に戻すのは `Ctrl+Alt+Win`。

`fast-log.txt` と `macos27-report-*.txt` にはPCの情報が入る。Issue に貼る前に中を見て、ユーザー名などを消して。

## iPad から操作する

iPad に macOS の画面を出して、指、Apple Pencil、マウス、キーボードで操作する。macOS の中には何も入れなくても動くので、最初の設定から iPad でできる。実機ではまだ確認していない。

1. 初めて入れるときは `Fast-macOS27.cmd` が聞くので `y` にする。もう macOS を入れてあるなら `iPad-Remote.cmd` を開く
2. ファイアウォールの許可を求められたら許可する (同じネットワークの中からだけ)
3. PC のブラウザに出る QR コードを、iPad の VM27 Remote アプリで読み取る。iPad と PC は同じ Wi-Fi につなぐ。アプリの入れ方は [ios/README.md](ios/README.md)

アプリが無くても、iPad のカメラで QR コードを読み取って Safari で開き、「ホーム画面に追加」すれば使える。

次からは `Fast-macOS27.cmd` で macOS を起動すると一緒に動く。

- 日本語をそのまま入れるのとコピペだけは、macOS の中に小さい補助が要る。アプリの「…」(Safari なら「?」)→「macOS の中の補助を入れる」で入る
- 音は iPad に来ない。画面は最大で1秒に20回の更新なので、動画やゲームには向かない
- アプリの通信は暗号化する。Safari では暗号化しないので、家の Wi-Fi だけで使って。QR コードのリンクを知っている人は macOS を操作できる。漏れたら PC のページの「リンクを作り直す」

## 速さ

Ryzen 5 3501U で、4 vCPU の arm64 Linux を QEMU の普通の翻訳 (TCG) と比べた短い計測。macOS での計測ではない。

| 項目 | TCG との比 |
|---|---|
| 整数 | 2.1倍 |
| 小数 | 6.6倍 |
| メモリ | 3.1倍 |
| プロセス作成 | 7.9倍 |
| 全CPU | 1.6倍 |

## できないこと

- Sidecar と AirDrop。VMに無線の機器が無い。ネットは有線として見えて、PCの回線を使う
- USB機器をVMに渡すこと
- VMの保存と再開

音は未確認。

## Apple の使用許諾

macOS の使用許諾は、macOS を Apple 製のMacで使う前提になっている。このリポジトリに macOS や Apple のファイルは入っていない。macOS は使う人が Apple から直接ダウンロードする。使うかどうかは、許諾を読んで自分で判断して。

macOS、Mac、iPad、Sidecar、AirDrop は Apple Inc. の商標。このプロジェクトは Apple とも steelbrain とも関係がない。

## 中身

| フォルダ | 中身 |
|---|---|
| `ipad/` | iPad から操作するアプリのソース (Go)。`build.sh` でビルドする |
| `ios/` | iPad アプリのソース (Swift) |
| `app/` | 起動ツール。Releases の zip はこれに、ビルドした部品を足したもの |
| `patches/` | QEMU と Rootstock への変更 |
| `build/` | ビルドの設定と、部品の試験に使ったもの。[手順](build/README.md) |
| `tests/` | 起動ツールの模擬テスト。偽のエンジンを使うので macOS は要らない |

テストは PowerShell 7 で、Linux で動かす。

```sh
pwsh tests/launcher.ps1
pwsh tests/fast.ps1
pwsh tests/ipad.ps1 "$PWD/app/displays.ps1"
pwsh tests/ipad-remote.ps1
(cd ipad && go test ./...)
node tests/ipad-e2e.js   # 本物の QEMU と Chrome を使う。puppeteer-core が要る
```

## 消し方

`%LOCALAPPDATA%\macos27` を消す。VMの中身も消える。

## 使っているもの

- [reims-vgpu](https://github.com/steelbrain/reims-vgpu)、[Rootstock](https://github.com/steelbrain/rootstock)、[qemu-reims-vgpu](https://github.com/steelbrain/qemu-reims-vgpu): steelbrain (Anees Iqbal)
- [QEMU](https://www.qemu.org/)

起動ツールと patch は、Claude を使って作った。

## ライセンス

GPL-2.0-or-later。[LICENSE](LICENSE) に全文がある。`patches/` の変更は、それぞれ元のプロジェクトのライセンスに従う。Releases の zip に入っている部品の一覧と、それぞれのソースとライセンスは [SOURCES.md](SOURCES.md) にある。ソースは同じ Release の `macos27-for-windows-sources.tar` に入っている。

Rootstock は GPL-2.0-or-later か LGPL-3.0-or-later のどちらかを選べて、その文は `LICENSES/` にある。
