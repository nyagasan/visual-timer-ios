# Macでのビルド手順（Claude生成コード用）

前提: Mac + Xcode 26、実機 iPhone 17 Pro（iOS 26）
注意: 無料の個人Apple ID（Personal Team）だと App Groups / Time Sensitive 通知のプロビジョニングで失敗する可能性がある（Claudeの実装ノート指摘）。失敗したら有料Developer Program側で署名するか、該当Capabilityを外して切り分ける

## 手順
1. このフォルダをMacに持っていく（git / AirDrop / iCloud等）
2. XcodeGenを使う場合: `brew install xcodegen` → フォルダで `xcodegen generate` → 生成された `.xcodeproj` を開く
   - ※ Claudeが `.xcodeproj` を直接同梱した場合はこの手順は不要
3. Signing & Capabilities（本体・Widget Extension の両ターゲット）:
   - 「Automatically manage signing」をON、Teamに自分のApple IDを選ぶ
   - Bundle ID が重複したら末尾を自分のものに変える（例: `com.<yourname>.visualtimer`）
   - App Groups を有効化し、両ターゲットで同じグループ（`group.com.naga.visualtimer` 仮。変えたら共有UserDefaultsのキーも一致させること）
   - 本体側: Live Activities は Info.plist の `NSSupportsLiveActivities` で有効（Capability追加は不要）
4. 実行先を実機 iPhone にして Run。初回は iPhone 側で「設定 > 一般 > VPNとデバイス管理」から開発者を信頼
5. AlarmKit の許可ダイアログは初回タイマー開始時に出る（`NSAlarmKitUsageDescription` 設定済みのはず）

## 実機チェックリスト
- [ ] カウントダウン開始 → ロック画面にLive Activity（バー＋残り時間）が出る
- [ ] Dynamic Island（最小表示/長押し展開）に残り時間が出る
- [ ] マナーモード＋集中モードONでも終了時に鳴る（AlarmKit）
- [ ] 充電＋横向きでStandByに大きく表示される
- [ ] ホーム画面ウィジェット追加 → 実行中の残り時間が進む、一時停止/再開が効く
- [ ] インターバル: 作業→休憩の切り替えとサイクル表示
- [ ] アプリを落としてもタイマーが正しく鳴る

## 詰まったら
- ビルドエラーの全文と、失敗したターゲット名をみゅーに送れば、Claude側で直して再生成する
