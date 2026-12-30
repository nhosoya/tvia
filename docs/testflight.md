# TestFlight内部テストへの配布（iOS）

通常の[ビルドとCI](build.md)では配布しない。GitHubの [TestFlight](../.github/workflows/testflight.yml) はmainへのpushでは署名もアップロードも行わない。Xcode Cloudとの共通の排他制御はないため、配布前に両方の待機・実行状況を確認する。

## Xcode Cloudから配布する場合

1. [手動のiOS Build](build.md#xcode-cloudのiosビルド) の成功と、対象のmain先端のSHAでGo CI・Apple CIが成功したことを確認する。GitHub側でuploadがスキップされ、別の配布が進行していないことを確認する。
2. App Store ConnectでTvia（`com.nhosoya.tvia`）のチーム、バージョン、処理中のビルドも含めた最新のビルド番号を確認する。Xcode Cloudの次の番号を同じバージョンの既存番号より大きく設定する。GitHubの手動復旧は複数桁の区切り付き番号を使うため、単純に試験ビルドの続きでよいとは限らない。
3. 配布の承認後、Xcode Cloudに手動起動のiOS Archiveを設定する。配布方法はTestFlight内部テスト専用、配布先は既存の内部テストグループに限定する。対象のmain先端が検証済みSHAと一致することを確認して一度だけ実行し、App Store Connectで処理完了とグループへの割り当てを確認する。自動開始条件は別途検討する。

## GitHub Actionsによる手動復旧

Xcode Cloudでの配布を止めた場合のみ使う。通常の手動実行でも `fallback_upload` は既定でオフになっている。

同じ実行の同じSHAでGo CI（Linux・macOS）とApple CIがすべて成功したら、配布枠を取得して対象SHAがmain先端の祖先であることを確認し、[アプリ差分](../scripts/testflight-changes.sh)を再判定する。新しい配布対象の変更があれば署名をスキップする。文書などの差分だけなら、検証済みの元のSHAを手動署名し、iOS Releaseを内部テスト専用でアップロードする。外部テストやApp Store審査への提出は行わない。GitHub側の配布は同時に1件だけ実行し、実行中の配布を後続のpushで中断しない。ビルド番号は枠の取得後にUTC時刻から採番する（2026年初からの10秒単位の通算値を下から2桁ずつ区切り、先頭の数に2を加える）。

1. Actionsで失敗箇所と後続の配布状況を調べる。アップロード開始後ならApp Store ConnectのTvia（`com.nhosoya.tvia`）で受理済みか確認する。処理中・受理済みの場合は重ねて送信しない。
2. 原因を解消し、配布待ち・実行中のジョブがないこととmainの内容を確認する。**Actions → TestFlight → Run workflow** で `main` を選び、採番予定が既存の番号を上回ることを確認して `fallback_upload` にチェックを入れ、新規実行する。変更の種類を問わず両CIから実行する。古い実行の再試行ではアップロードしない。
3. App Store Connectで処理状況と内部テストグループへの割り当てを確認する。

## 輸出コンプライアンス

初回の1.0（1.1）は「② 標準暗号・フランス配信なし」で申告し、Apple APIで `usesNonExemptEncryption=false` を確認済み。この条件に基づき[Info.plistの入力](../apps/apple/App/Bonjour.plist)に `ITSAppUsesNonExemptEncryption` を真偽値の `false` として明記し、Apple CIでiOS Releaseアーカイブ内の生成済みInfo.plistの型と値を検証する。暗号化の利用方法、依存ライブラリ、配布先（フランスを含む）を変更するときは、mainへのマージ前に申告内容とこの設定を再評価する。

## GitHubの署名設定

GitHub Environment `testflight` の変数 `APPLE_TEAM_ID` と次のSecretsを使う。Environmentの配布可能ブランチもmainに限定することを推奨する。

- 署名用の `APPLE_CERTIFICATE_BASE64`（秘密鍵を含むApple DistributionのP12）、`APPLE_CERTIFICATE_PASSWORD`、`APPLE_PROFILE_BASE64`（同じチーム・証明書・バンドルID用のApp Store Connectプロファイル）。
- アップロード用の `ASC_API_KEY_BASE64`（p8）、`ASC_KEY_ID`、`ASC_ISSUER_ID`。

OpenSSL 4で作成したP12はランナー上でmacOSが読み込める形式に一時変換する。署名情報、アーカイブ、配布ログは公開しない。失敗時も秘密値や生ログをPRやIssueに貼らない。
