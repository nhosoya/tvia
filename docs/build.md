# ビルドとCI

リポジトリ直下で実行する。実機接続・アプリ起動・署名は不要。[Goの基本検証](../AGENTS.md#検証)に加え、変更箇所に応じて次を確認する。

| 変更箇所 | 確認方法 |
|---|---|
| CLI・外部adb | [Go CI](../.github/workflows/ci.yml) と同じく `CGO_ENABLED=0 go build -trimpath -o bin/tvia ./cmd/tvia`。互換用は出力とパッケージの両方を `firetv` に変更。Xcode不要 |
| `internal/tvia`・`bridge/apple`・Goモジュール・Appleアプリ | Apple Silicon Macで `./scripts/check-apple.sh`。Codex Cloudでは対象SHAのApple CIを確認 |
| CI・ビルドスクリプト | シェルの構文確認は `bash -n scripts/check-apple.sh`（変更したファイルに置換）、差分判定は `bash scripts/testflight-changes-test.sh`。Actionsの参照変更は [ロック更新](../AGENTS.md#検証) も行う |

## GitHub Actionsの起動条件

| イベント | Go CI | Apple CI | GitHubからの配布 |
|---|---|---|---|
| PR | 全件 | [apple.yml の paths](../.github/workflows/apple.yml) に一致 | なし |
| mainへのpush | 全件 | [アプリ差分](../scripts/testflight-changes.sh) あり | なし |
| mainでTestFlightを新規手動実行 | 全件 | 差分を問わず実行 | 既定はなし。[手動復旧](testflight.md) 時のみ明示的に有効化 |

mainへのpushでは [TestFlight](../.github/workflows/testflight.yml) が両CIを呼ぶ。**TestFlightの実行名だけではアップロードの有無は分からない。** 検証だけなら `CI` と `Apple` を個別に手動実行できる。

PRでは `apps/apple/**`、`internal/**`、`scripts/**` などが広く対象。例えばApple README、Swiftテスト、`internal/cli` だけの変更でもApple CIが走る。mainではアプリ本体・プロジェクト・設定、ブリッジ、共有コア、Goモジュール、生成・アーカイブ・署名スクリプトに絞り、Markdown・Goテスト・testdataを除く。前述の例はすべて対象外。

push前後のコミットを指定して `bash scripts/testflight-changes.sh BEFORE_SHA AFTER_SHA` で判定を再現できる。削除・移動も含む。配布対象を変えたら、手動復旧時の再比較にも同じ判定を使うため、[判定テスト](../scripts/testflight-changes-test.sh) とPR側の対象範囲も確認する。

## Appleの署名なし検証

- [go.mod](../go.mod) 指定のGoをPATHに用意する。[コア生成](../scripts/build-apple-core.sh) は `GOTOOLCHAIN=local`、`GOPROXY=off`。GitHubでは `xcode-27` 上のXcode 27.2を使用。ローカルは `DEVELOPER_DIR` で変更できる。SwiftPMは [Package.resolved](../apps/apple/Tvia.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved) に固定し、初回取得にはネットワークが必要。
- [check-apple.sh](../scripts/check-apple.sh) は `TviaCore.xcframework`（arm64のmacOS・iOS・iOS Simulator）を再生成し、macOSとiOS SimulatorのDebugビルド、iOS Releaseアーカイブ、macOS上のSwift合成テストを順に実行する。生成先は `apps/apple/Frameworks/` と `apps/apple/build/`。コミットしない。
- [archive-ios.sh](../scripts/archive-ios.sh) は署名なし検証とGitHubの署名付き配布で共用する。生成済みInfo.plistの `DTSDKName` がiOS SDK 27以上、`ITSAppUsesNonExemptEncryption` が真偽値の `false` であることを検査する。[最低対応OS](../apps/apple/Tvia.xcconfig) はiOS 17・macOS 14。
- SwiftテストはXCTestではなく、各ファイルの `@main` から実行する。新しい `apps/apple/Tests/*Tests.swift` はスクリプトの `case` にコンパイル対象とリンク設定を登録する。未登録なら失敗する。ConnectionTestsはmacOSビルドの成果物を使い、模擬通信と自己診断7項目を検証する。ビルド済みのテストだけを再実行する例は `./apps/apple/build/ConnectionTests`。ソース変更後は再コンパイルが必要。

## Xcode CloudのiOSビルド

Xcode Cloudのワークフロー設定はリポジトリ外にある。実際の開始条件・配布状態はApp Store Connectで確認する。ビルドだけを試す場合は既存のTvia（`com.nhosoya.tvia`）、`apps/apple/Tvia.xcodeproj`、共有スキーム `Tvia`、iOS 27 SDK以上を選び、手動の **Build / iOS** のみにする。自動開始、外部PR、Archive、配布は設定しない。

[ci_post_clone.sh](../apps/apple/ci_scripts/ci_post_clone.sh) はGoがなければHomebrewで導入し、go.modのパッチ版まで一致するツールチェーンを選ぶ。XCFrameworkを生成し、SwiftテストのうちGuideTimeTestsだけを実行する。ログでGoの版、番組表テストの `PASS`、iOSビルドの成功を確認する。Go CI、残りのSwiftテスト、Releaseアーカイブの検査は別途確認する。
