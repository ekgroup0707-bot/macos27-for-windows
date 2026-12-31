# 配布用zipに入っている部品とソース

ソースは、同じ Release にある `macos27-for-windows-sources.tar`。ライセンス文は `licenses/<名前>/`。`*.tar.xz` のうち上流が git のものは、使ったコミットの `git archive` で作った。sha256 は、ここに置いたファイルの値。

## 本体

| 部品 | 版 | 入手元 | ソース | 当てた変更 |
|---|---|---|---|---|
| QEMU (qemu-reims-vgpu) | 7747a17 | https://github.com/steelbrain/qemu-reims-vgpu (7747a17a7e39b273985efc0d8038f3c56d4a2ec4) | `qemu-reims-vgpu-7747a17.tar.xz` | qemu-reims-vgpu-7747a17.patch |
| reims-vgpu | 383581f | https://github.com/steelbrain/reims-vgpu (383581f9353dddb1d0ab76fc07f5e115801222ae) | `reims-vgpu-383581f.tar.xz` | reims-vgpu-383581f.patch (Cargo.lock だけ) |
| metal2vulkan (reims-vgpuに入る) | 00cbdd1 | https://github.com/steelbrain/metal2vulkan (00cbdd185e57d418cadcdcabf92f88a6f0104c5b) | `metal2vulkan-00cbdd1.tar.xz` | なし |
| Rootstock、新しい方 (compare/new.bin) | dc87514 | https://github.com/steelbrain/rootstock (dc875142ec061e4c103a70b62fce29811a8bf337) | `rootstock-dc87514.tar.xz` | rootstock-dc87514-new.bin.patch |
| Rootstock、前の方 (compare/old.bin、qemu/share/rootstock.bin) | 4565976 | https://github.com/steelbrain/rootstock (45659767e7d1f858ac602963c2e47a41063af0a8) | `rootstock-4565976.tar.xz` | rootstock-4565976-old.bin.patch |
| Ambrosia (firmware/ambrosia.bin。公式の配布物そのまま) | 0.1.7 | https://github.com/steelbrain/ambrosia (tag v0.1.7, 50eaea1e32a73a0dd41e0f049173274721bd5706) | `ambrosia-0.1.7.tar.xz` | なし |

- `qemu-reims-vgpu-7747a17.patch` は、zip の `patches/rootstock-windows.patch` と同じ。新しいファイル (Windows用アクセラレータ) も入っている。
- `rootstock-dc87514-new.bin.patch` は、zip の `patches/rootstock-monitor.patch` と同じ。
- `rootstock.bin` は Rust の標準ライブラリ以外の外部 crate を使っていない。

## qemu-system-aarch64.exe に静的リンクしたライブラリ

リンクのコマンド (ninja の build.ninja) から拾った。

| 部品 | 版 | 入手元 | ソース | 当てた変更 | ライセンス |
|---|---|---|---|---|---|
| GLib (glib, gobject, gio, gmodule) | 2.82.5 | https://github.com/GNOME/glib (tag 2.82.5, 4fc67fd461bfbf13c32579690f6280b0d0d0350d) | `glib-2.82.5.tar.xz` | なし | LGPL-2.1-or-later |
| gvdb (GLibの中) | 0854af0 | https://github.com/GNOME/gvdb (0854af0fdb6d527a8d1999835ac2c5059976c210) | `gvdb-0854af0.tar.xz` | なし | LGPL-2.1-or-later |
| proxy-libintl (libintl.a) | 0.5 | https://github.com/frida/proxy-libintl (33934de09af6a6627eb44e310a8079df009abdbb) | `proxy-libintl-0.5.tar.xz` | なし | COPYING を参照 |
| libffi | 3.4.6 | https://github.com/libffi/libffi (tag v3.4.6, 3d0ce1e6fcf19f853894862abcbac0ae78a7be60) | `libffi-3.4.6.tar.xz` | なし | MIT |
| PCRE2 (8ビット版、JITあり。sljitを含む) | 10.44 | https://github.com/PCRE2Project/pcre2 (tag pcre2-10.44, 6ae58beca071f13ccfed31d03b3f479ab520639b) | `pcre2-10.44.tar.xz` | ソースの変更なし。autotoolsが src/config.h.in を作り直しただけ (コメントの引用符の差) | BSD-3-Clause (例外つき。LICENCE を参照) |
| zlib | 1.3.1 | https://github.com/madler/zlib (tag v1.3.1, 51b7f2abdade71cd9bb0e7a373ef2610ec6f9daf) | `zlib-1.3.1.tar.xz` | なし | Zlib |
| Zstandard (libzstd) | 1.5.5 | http://archive.ubuntu.com/ubuntu/pool/main/libz/libzstd/ (Ubuntu 24.04 のソース。dsc に書かれた sha256 と一致) | `libzstd_1.5.5+dfsg2.orig.tar.xz` | なし (Debianのパッチは当てていない) | BSD-3-Clause OR GPL-2.0 |
| pixman | 0.42.2 | http://archive.ubuntu.com/ubuntu/pool/main/p/pixman/ (同上) | `pixman_0.42.2.orig.tar.gz` | なし (同上) | MIT |
| libslirp | 4.7.0 | http://archive.ubuntu.com/ubuntu/pool/main/libs/libslirp/ (同上) | `libslirp_4.7.0.orig.tar.bz2` | なし (同上。Ubuntuの修正パッチも当てていない) | BSD-3-Clause (COPYRIGHT を参照) |
| Nettle (mini-gmp入り、hogweedなし) | 3.9.1 | http://archive.ubuntu.com/ubuntu/pool/main/n/nettle/ (同上) | `nettle_3.9.1.orig.tar.gz` | なし (同上) | LGPL-3.0-or-later OR GPL-2.0-or-later |
| libfdt (QEMUのsubproject dtc) | b6910be | https://gitlab.com/qemu-project/dtc (b6910bec11614980a21e46fbccc35934b671bd81) | `dtc-b6910be.tar.xz` | なし | GPL-2.0-or-later OR BSD-2-Clause |
| keycodemapdb (QEMUのsubproject。生成した表だけ入る) | f5772a6 | https://gitlab.com/qemu-project/keycodemapdb (f5772a62ec52591ff6870b7e8ef32482371f22c6) | `keycodemapdb-f5772a6.tar.xz` | なし | GPL-2.0 OR BSD-3-Clause |

このほかに次のものも入っている。

- **reims-vgpu の静的ライブラリ**: 下の Rust crate と SDL 3.4.22 (`sdl3-src` の crate にソースごと入っている)。
- **Rust の標準ライブラリ**: rustc 1.101.0-nightly (1c3a65069 2026-11-02)、toolchain は nightly-2026-11-03。ソースは `rust-src-nightly-2026-11-03.tar.xz`。ライセンス文は `licenses/rust-std/`。
- **llvm-mingw の実行時の部品**: mingw-w64 の CRT と compiler-rt。下の「llvm-mingw」。

libusb は使っていない。spice-protocol 0.14.3 はヘッダーだけ (Ubuntu の libspice-protocol-dev 0.14.3-1)。ソースは入れていない (ヘッダーだけなので)。

## reims-vgpu-compile.exe

reims-vgpu 383581f のプログラム。入っているのは下の Rust crate、metal2vulkan、Rust の標準ライブラリ、llvm-mingw の実行時の部品。上の GLib などの C のライブラリは、ビルドの設定では渡していない。

## Rust crate (両方の exe)

`sources/rust-crates.tar` に、crates.io の `.crate` を50個、そのまま入れてある。一覧は `cargo tree --target x86_64-pc-windows-gnullvm -e normal,build` で出した。だからビルドの間だけ使う crate (syn、cc など) も混ざっている。ライセンス文は `licenses/rust-crates/<名前>/`。

| crate | ライセンス |
|---|---|
| ash v0.38.0+1.3.281 | MIT OR Apache-2.0 |
| block-buffer v0.12.1 | MIT OR Apache-2.0 |
| cc v1.5.1 | MIT OR Apache-2.0 |
| cfg-if v1.0.5 | MIT OR Apache-2.0 |
| cmake v0.1.58 | MIT OR Apache-2.0 |
| const-oid v0.10.3 | Apache-2.0 OR MIT |
| cpufeatures v0.3.1 | MIT OR Apache-2.0 |
| crypto-common v0.2.2 | MIT OR Apache-2.0 |
| digest v0.11.3 | MIT OR Apache-2.0 |
| find-msvc-tools v0.1.14 | MIT OR Apache-2.0 |
| hybrid-array v0.4.15 | MIT OR Apache-2.0 |
| itoa v1.0.18 | MIT OR Apache-2.0 |
| libloading v0.8.9 | ISC |
| lock_api v0.4.14 | MIT OR Apache-2.0 |
| log v0.4.34 | MIT OR Apache-2.0 |
| memchr v2.8.3 | Unlicense OR MIT |
| parking_lot v0.12.5 | MIT OR Apache-2.0 |
| parking_lot_core v0.9.12 | MIT OR Apache-2.0 |
| proc-macro2 v1.0.107 | MIT OR Apache-2.0 |
| quote v1.0.47 | MIT OR Apache-2.0 |
| rpkg-config v0.1.2 | Zlib OR MIT OR Apache-2.0 |
| scopeguard v1.2.0 | MIT OR Apache-2.0 |
| sdl3-src v3.4.22 | Zlib |
| sdl3-sys v0.7.4+SDL-3.4.22 | Zlib |
| serde_core v1.0.229 | MIT OR Apache-2.0 |
| serde_json v1.0.151 | MIT OR Apache-2.0 |
| sha2 v0.11.1 | MIT OR Apache-2.0 |
| shlex v2.0.1 | MIT OR Apache-2.0 |
| smallvec v1.16.2 | MIT OR Apache-2.0 |
| syn v2.0.119 | MIT OR Apache-2.0 |
| syn v3.0.6 | MIT OR Apache-2.0 |
| thiserror v2.0.21 | MIT OR Apache-2.0 |
| thiserror-impl v2.0.21 | MIT OR Apache-2.0 |
| typenum v1.20.1 | MIT OR Apache-2.0 |
| unicode-ident v1.0.26 | (MIT OR Apache-2.0) AND Unicode-3.0 |
| windows v0.62.2 | MIT OR Apache-2.0 |
| windows-collections v0.3.2 | MIT OR Apache-2.0 |
| windows-core v0.62.2 | MIT OR Apache-2.0 |
| windows-future v0.3.2 | MIT OR Apache-2.0 |
| windows-implement v0.60.2 | MIT OR Apache-2.0 |
| windows-interface v0.59.3 | MIT OR Apache-2.0 |
| windows-link v0.2.1 | MIT OR Apache-2.0 |
| windows-numerics v0.3.1 | MIT OR Apache-2.0 |
| windows-result v0.4.1 | MIT OR Apache-2.0 |
| windows-strings v0.5.1 | MIT OR Apache-2.0 |
| windows-sys v0.61.2 | MIT OR Apache-2.0 |
| windows-threading v0.2.1 | MIT OR Apache-2.0 |
| zerocopy v0.8.58 | BSD-2-Clause OR Apache-2.0 OR MIT |
| zerocopy-derive v0.8.58 | BSD-2-Clause OR Apache-2.0 OR MIT |
| zmij v1.0.23 | MIT |

ライセンス文が crate の中に無かったもの: なし。

## llvm-mingw (libunwind.dll、libwinpthread-1.dll、実行時の部品)

- 版: 20251216、UCRT。clang 21.1.8 (llvm-project 2078da43e25a4623cab2d0d60decddf709aaea28)、mingw-w64 のヘッダーは 14.0。
- 使ったアーカイブの中のフォルダ名: `llvm-mingw-20251216-ucrt-ubuntu-22.04-x86_64`。配布元は https://github.com/mstorsjo/llvm-mingw/releases (tag 20251216)。
- そのアーカイブの sha256: `db561734a05eb4a0695d5e901aadd6c1cda74bba4c9e102b677f81c6fd59849a`
- 2つの DLL は、配布されているビルド済みのものを写しただけ。ソースは `llvm-runtimes-21.1.8.tar.xz` (llvm-project から compiler-rt と libunwind のあたりだけ)、`mingw-w64-c4ae0f47.tar.xz`、ビルドのスクリプトは `llvm-mingw-20251216.tar.gz`。

## compare/Image と compare/compare.cpio

- **Image**: Linux 6.8.12。Ubuntu 24.04 の `linux-source-6.8.0` 系のソースツリー。パッケージの細かい版は記録が残っていないので、ビルドに使ったツリーをそのまま固めた (`linux-6.8.12-ubuntu.tar.xz`)。設定は `compare-tools.tar.xz` の `kernel.config` (最後の .config) と `wanted` (`allnoconfig` に足した行)。リポジトリの `build/compare/linux-config.txt` は `wanted` の方。
  コンパイラは aarch64-linux-gnu-gcc 13.3.0-6ubuntu2~24.04.2。手順 (コマンドの記録が無いので設定から組み立てた形。やり直しての確認はしていない):
  `make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- O=../out olddefconfig Image` (`out/.config` に `kernel.config` を置く)
- **compare.cpio の init**: `aarch64-linux-gnu-gcc -O2 -static -o init init2.c` (strip なし)。今やり直して、中の init と1バイトも違わないことを確かめた。`init2.c` はリポジトリの `build/compare/compare-init.c` と同じ。
- **compare.cpio**: 空の `proc` と `dev`、それに `init` を入れた newc 形式の cpio。
- init には glibc 2.39 (libc6-dev-arm64-cross 2.39-0ubuntu8cross1) が静的に入っている (LGPL-2.1-or-later)。ソースは `glibc_2.39*` (Ubuntu 2.39-0ubuntu8)。

## ビルドの引数

スクリプトと設定は `build-scripts.tar.xz`。パスの `/home/claude/winl` は、静的ライブラリの置き場。

- meson 1.8.2 の共通: `--cross-file crossl.txt --prefix=… -Dbuildtype=release -Ddefault_library=static`
- GLib: `-Dtests=false -Dintrospection=disabled -Dnls=disabled -Dglib_debug=disabled`
- pixman: `-Dtests=disabled -Dgtk=disabled -Dlibpng=disabled -Dopenmp=disabled`
- zstd (`build/meson`): `-Dbin_programs=false -Dbin_contrib=false`
- libslirp: 共通のものだけ
- libffi: `./configure --host=x86_64-w64-mingw32 --disable-shared --enable-static --disable-docs`
- PCRE2: `./configure --host=x86_64-w64-mingw32 --disable-shared --enable-static --enable-jit`
- Nettle: `./configure --host=x86_64-w64-mingw32 --disable-shared --enable-static --disable-openssl --disable-documentation --enable-mini-gmp --disable-public-key --enable-fat` (`desdata` はビルドするPC用にコンパイルして動かした)
- zlib: `make -f win32/Makefile.gcc PREFIX=x86_64-w64-mingw32-` の `libz.a` (引数は記録から推定)
- QEMU: `qemu-configure.txt` の行。reims-vgpu: `reims-build.sh`
- exe は strip 済み

## ソースの sha256

```
8c06483ad4cb448d6b637016642a162a343858d86bcc758e0b586cd69b91cd0f  ambrosia-0.1.7.tar.xz
cd28a1b944df5e564e05d0cbbfe7f49aaeb1f6d7e744b64ad2d82ee075cb979c  build-scripts.tar.xz
c7c1cea719c90cb9e4c2fac539ad677224a143deed30337343ecc7f1282b6a44  compare-tools.tar.xz
bb765a094da6e71b26f7acfb1a842e1b59f520e941cb76c2fa3c638fbc14cd18  dtc-b6910be.tar.xz
ca88075dcc213d32c1811b696419e3b3550c6209b6f82115eb6a39f77530247e  glib-2.82.5.tar.xz
24d8627f34850f05554158b085499d255c67af27be9762d6a911b168852c1dd2  glibc_2.39-0ubuntu8.debian.tar.xz
af44b50b4aba75916f920337523d89698c465fafb720268bb87b2555000bea7a  glibc_2.39-0ubuntu8.dsc
f77bd47cf8170c57365ae7bf86696c118adb3b120d3259c64c502d3dc1e2d926  glibc_2.39.orig.tar.xz
601d5ccf91dc08e2ad6430c77e63f0fadf479318577160d1ec3e8cb2a29fd3f5  gvdb-0854af0.tar.xz
ec33ca9840cede527afa200c0784a8362944637df09d44bedfee685fb861b0c3  keycodemapdb-f5772a6.tar.xz
4f935b0cad42097bbced8497bb5cfeca10fdb1a6dc43a20fc2633cad3a200dca  libffi-3.4.6.tar.xz
358ce8b6ea59ec9deac937cc754f0115b992839e7b0cddf30ffb8f77dc21da82  libslirp_4.7.0.orig.tar.bz2
d7cf3c10d416fd999cb8fcf7685d9268ba7bec8eb78121fc2d0d916fa393d22b  libzstd_1.5.5+dfsg2.orig.tar.xz
5ed172f21de0a574ef7448cd8e6e3e410a229a3458656e0cbc0e19539a2c4db2  linux-6.8.12-ubuntu.tar.xz
326980d3a7a57fd1a47d7e81bf52c02ffadb0f67730fa92e358092c26bf6c6ac  llvm-mingw-20251216.tar.gz
3a1f79b9d733db66edd87c3ab68ec9a1ab461d517e611f2f75020da44a75b3c6  llvm-runtimes-21.1.8.tar.xz
ab487375bd1ea767a3d27549e44984959a302594c1af2e522613fa2d0243af3b  metal2vulkan-00cbdd1.tar.xz
02843ffc3d02eb9dd03213a5bbf2d1daa92ba5904d81bea103c7ebf80d96b219  mingw-w64-c4ae0f47.tar.xz
ccfeff981b0ca71bbd6fbcb054f407c60ffb644389a5be80d6716d5b550c6ce3  nettle_3.9.1.orig.tar.gz
ad8b66a15146fb16e3cffc8a3d10f8ab91e35267fccfac8469c64514b5caa34a  pcre2-10.44.tar.xz
ea1480efada2fd948bc75366f7c349e1c96d3297d09a3fe62626e38e234a625e  pixman_0.42.2.orig.tar.gz
96dab53cf5a2af64e9c11557255f490a7c9e798a88455608bd8399456987d6b2  proxy-libintl-0.5.tar.xz
d71d2cd8eee50938d61c7771d4d78dff7bb37f78a76e590d98c00c01cbcd9e0d  qemu-reims-vgpu-7747a17.patch
d7f43a4cac2028e0221379b4b9468ecb3a3438c1f366f4e29f06e7067059525f  qemu-reims-vgpu-7747a17.tar.xz
3d1b4f3b6de289dcbe490641b34051cd9509a291d5dfba49678bc4751a6d726c  reims-vgpu-383581f.patch
977ef51fe3ed5e0a38060e5ff25553153cffdb7150d3a27f11983d6e81646154  reims-vgpu-383581f.tar.xz
44589b872ac9042d1cb811a2d0ed106a32a95e9133f489bdc86d3dc6e282d8e2  rootstock-4565976-old.bin.patch
04c113bc7fab32e1cab9c9a21873b6cfc8ca53616d9399b8bd8ad2b8e8bd2f7d  rootstock-4565976.tar.xz
9d6d3c43b3e24a8c6dd1dd7873803fd3a161ec1af5365d3e3e61de7037644581  rootstock-dc87514-new.bin.patch
7bb1c2c906476da6e7516f80c804383f16c0840926f6ec59eea2294faddfd96d  rootstock-dc87514.tar.xz
f338e6722801f82ce0e823a51a569b0d1b343b3c7a5f4109ae7679c0c01beddd  rust-crates.tar
7cf51b9b1323f66a3b767306e578ca81e99b58ed4c3dd4754b33ce61ffd5938f  rust-src-nightly-2026-11-03.tar.xz
a63a21dc0106360d737789f7fdc874cc60e67fe1e731d61fb370664433986c18  zlib-1.3.1.tar.xz
```

## ipad/macos27-ipad.exe

このリポジトリの `ipad/` のソースから Go 1.27.5 でビルドした (GPL-2.0-or-later)。zip にもソースが `ipad/src/` に入っている。静的に入っている部品とライセンス文は `licenses/ipad/`。

| 部品 | 版 | 入手元 | ライセンス |
|---|---|---|---|
| Go の標準ライブラリ | 1.27.5 | https://go.dev | BSD-3-Clause |
| coder/websocket | 1.8.17 | https://github.com/coder/websocket | ISC |
| rsc.io/qr | 0.2.0 | https://github.com/rsc/qr | BSD-3-Clause |
| golang.org/x/sys | 0.51.0 | https://golang.org/x/sys | BSD-3-Clause |
