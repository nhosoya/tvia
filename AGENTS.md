# Tvia

Go CLI と SwiftUI アプリが Go コアを共有する。Go のバージョンは [go.mod](go.mod) に合わせ、標準ライブラリを優先する。Skill や自然言語処理は同梱しない。

## 作業環境

- 最初に `git status -sb` と基点を確認する。Codex Cloud ではタスクの作業領域をそのまま使う。ローカルで並行開発するときは `git worktree list` を確認し、最新の `origin/main` を基点とする専用 worktree・ブランチを使う。
- 他の作業や履歴を上書きしない。自分の変更だけをコミットし、push・PR 作成・マージはそれぞれ依頼された範囲で行う。

## 実機とプライバシー

- **Cloud・CI では実機利用禁止。** LAN 探索、テレビへの接続、アプリの通常起動（自動接続あり）を行わない。実機の設定・履歴・鍵・署名情報を持ち込まない。
- ローカルの実機利用は今回のチャットで指定された所有テレビ1台・時間帯・操作に限る。検出・状態取得・撮影も対象。同時に使うのは1チャットのみ。電源操作・設定変更は別途事前確認し、無断で音量を上げない。上限指定時は再生・起動前にも音量を確認し、超過・確認不能なら止める。選択先不明の決定や連打を避ける。終了時に操作と最終状態を報告する。
- 購入・課金、録画削除・予約変更、DRM 回避、root 化、ファームウェア改変は禁止。
- IP、実機画像・ダンプ・生ログ、視聴履歴、個人情報、認証・署名情報をコミットや CI 出力に含めない。外部番組表に接続先や選局情報を送らない。

## 実装の境界

- `cmd/tvia` と互換用の `cmd/firetv` は `internal/cli` で引数・出力・終了値を共有し、`internal/adbexec` で外部 adb を呼ぶ。接続先は `--target` または `TVIA_TARGET`（旧名 `FIRETV_TARGET`）のみを使い、探索しない。旧コマンドは新しい環境変数を参照しない。stdout の JSON と終了値を維持し、変更時は [コマンドリファレンス](docs/commands.md) とテストを更新する。Xcode は不要。
- `internal/tvia` は操作と観測を担当し、通信は注入する。Panasonic 固有処理は分離する。許可した操作を通信前に全件検証し、自由なシェル入力は受け付けない。接続確認と操作を分け、タイムアウト・送達不明時は別経路でも再送しない。送信成功と画面上の成功を区別する。
- `bridge/apple` は Go・Swift 間の契約、`apps/apple` は UI と端末通信。共有 API の変更は両側で検証し、破壊的変更は事前に移行案を共有する。
- [Apple アプリ](apps/apple/README.md) の Bonjour は信頼できる LAN に限る。IP や履歴を総当たりせず、候補が曖昧ならユーザーに選択を求める。操作前に機種を確認し、手動切断・自動接続オフを尊重する。鍵は Keychain に保存し、初回の指紋照合と承認は本人が行う。

## 検証

合成データと偽の通信（ADB・Bonjour・HTTPS）だけを使う。リポジトリ直下で実行する。

```sh
unset TVIA_TARGET TVIA_HOST TVIA_TEST FIRETV_TARGET FIRETV_HOST FIRETV_TEST TV_HOST DIAL_PIN_DIALOG TVIA_TIMING
export TVIA_ADB=/usr/bin/false FIRETV_ADB=/usr/bin/false
gofmt -l .
go mod tidy -diff
go vet ./...
go test ./...
```

- 整形は担当ファイルのみ。CLI 互換性は `TestCLIContract`、並行処理・通信の変更は `go test -race ./...` でも確認する。
- 共有コア・ブリッジ・Apple 関連は Apple Silicon Mac で `./scripts/check-apple.sh`、Codex Cloud では [Apple CI](.github/workflows/apple.yml) で検証する。[ビルドとCI](docs/build.md) に変更別の手順、PR と main の起動条件、Xcode Cloud の検証範囲をまとめている。
- main への push では [TestFlight](.github/workflows/testflight.yml) が CI を呼び出す。検証目的で `fallback_upload` を有効にしない。[配布手順](docs/testflight.md) は配布作業時に参照する。
- PR 作成後は対象コミットの [Go CI](.github/workflows/ci.yml) と変更対象に応じた Apple CI を確認する。失敗時はログを調べ、修正後に再確認する。未実施・確認不能の検証を明記する。実機確認済みと記録するのは実測した範囲に限る。
- Actions は原則として最新の安定版を使い、`uses` 変更時は `gh actions-lock` と `gh actions-lock --verify` を実行し、`.github/workflows/actions.lock` もコミットする。
