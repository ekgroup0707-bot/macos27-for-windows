# VM27 Remote (iPad アプリ)

iPad から、Windows の PC で動いている macOS 27 を見て操作するアプリ。PC 側は `iPad-Remote.cmd`。iPadOS 17 以降。

Mac が無くても、GitHub Actions の Mac でビルドして TestFlight で iPad に入れられる。Apple Developer Program への加入が要る。

## TestFlight で入れる

1. [Identifiers](https://developer.apple.com/account/resources/identifiers/list) で App ID を作る。種類は App、Bundle ID は Explicit で `io.github.ekgroup0707-bot.vm27remote`。Capabilities は何も選ばない
2. [App Store Connect](https://appstoreconnect.apple.com/apps) の「+」→ 新規 App。プラットフォームは iOS、バンドル ID は 1 のもの。名前はほかの人と重ならないもの
3. [API キー](https://appstoreconnect.apple.com/access/integrations/api) のチームキーを、アクセス「Admin」で作る。`.p8` は1回しか落とせない。Admin でないと、Mac 無しの署名 (クラウド署名) ができない
4. リポジトリの Settings → Secrets and variables → Actions に 4つ入れる

| 名前 | 中身 |
|---|---|
| `ASC_KEY_ID` | キー ID |
| `ASC_ISSUER_ID` | Issuer ID |
| `ASC_KEY_P8` | `.p8` の中身を全部 (`-----BEGIN` の行から) |
| `APPLE_TEAM_ID` | [メンバーシップの詳細](https://developer.apple.com/account#MembershipDetailsCard) のチーム ID (10文字) |

5. `testflight` ブランチに push すると、ビルドして送る
6. App Store Connect の TestFlight で内部テストのグループを作り、自分を入れる。iPad の TestFlight アプリに出る

`.p8` は人に渡さない。チャットや Issue にも貼らない。TestFlight のビルドは90日で切れるので、そのときはもう一度送る。

## 作りとテスト

- `App/Wire.swift`: PC との通信。TLS を使い、QR コードで受け取った証明書の指紋と同じ相手だけにつなぐ
- `App/ScreenView.swift`: 画面と、指、Apple Pencil、マウス
- `App/RemoteViewController.swift`: ボタン、キーボード、コピペ
- テストは Mac で `tests/ios-e2e.sh`。シミュレーターから本物の QEMU を操作して、届いたことを QEMU の記録で確かめる
