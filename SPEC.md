# Visual Timer — iOS移植仕様 v1

元ネタ: `original/visual-timer.html`（単一HTML、約12KB）

## 元アプリの機能（全て移植対象）
- 3モード: カウントダウン / カウントアップ（ストップウォッチ） / インターバル（作業⇄休憩×サイクル数、最終休憩なし）
- 視覚表現: 40本バーの残量表示（%連動）、%表示、LCD風の大数字 HH:MM:SS、状態表示 READY/RUN/PAUSE/END
- プリセット: 1/3/5/10/15/25/30/60分
- 調整: −1分 / ＋1分 / ＋5分 / ＋10分（実行中の加算も可）
- 設定の永続化（HTML版はlocalStorage → iOS版はApp Group共有UserDefaults）
- 終了音 ON/OFF、バーの方向（左→右 / 右→左）
- 終了時の点滅表示
- 時刻計算は deadline（終了時刻）ベースでドリフトしない（HTML版と同じ方式を踏襲）

## iOS版アーキテクチャ決定
- **SwiftUI ネイティブ**（WKWebViewラッパーは不可。Live Activity / Widget / StandBy がネイティブ前提）
- **Deployment Target: iOS 26**（ユーザーの実機 iPhone 17 Pro 前提）
  - カウントダウン/インターバルの「鳴動」は **AlarmKit** を第一選択にする。理由: サイレント/集中モードを突破して鳴り、ロック画面/Dynamic Island/StandBy/Apple Watch にシステムUIで出る、終了音の信頼性がローカル通知より一段高い
  - AlarmKit の countdown Live Activity のカスタムUI側で40本バー表現を出す
  - AlarmKit 未許可時のフォールバック: ローカル通知（UNCalendar/UNTimeInterval）＋通常の ActivityKit Live Activity
  - ストップウォッチは鳴動不要なので通常の ActivityKit Live Activity
- 状態の単一の真実: `endDate / startDate / pausedAt / total / mode / phase / cycle` を保持し、残り時間は常に日付から導出する。1秒タイマーで加減算しない
- Live Activity / Widget の刻みは `Text(timerInterval:countsDown:)` と `ProgressView(timerInterval:)` に任せる（システムが描画するのでアプリがスリープしても進む。毎秒 update を送らない）
- 共有: App Group (`group.com.naga.visualtimer` 仮) でアプリ⇄Widget Extension 間共有。Live Activity の ContentState は 4KB 以下を厳守（日付と最小限の状態のみ）
- Live Activity の上限: アクティブ最大8時間（それ以上はシステム終了）。このタイマーの実用域（最大99時間設定可のHTML仕様）との差は、8時間超では Live Activity なし＋通知のみに degrade して明記する
- StandBy: 専用APIはない。対応は (1) Live Activity が StandBy に自動表示される、(2) Widget が StandBy スタックに追加できる形（`.systemLarge` 相当の横長・大数字・バー全幅レイアウト）にする、の2点で満たす
- Widget: ホーム画面 (small/medium/large) + ロック画面アクセサリ。iOS 17+ の App Intents でウィジェット/Live Activity から一時停止・再開できる対話操作を付ける
- 終了音: HTML版の 820Hz×3回ビープ相当を、AlarmKit のカスタムサウンド or ローカル音源生成で再現する

## ターゲット構成
1. `VisualTimer`（本体アプリ）: LCD風メイン画面、プリセット、インターバル設定、オプション
2. `VisualTimerWidgets`（Widget Extension）: ホーム/ロック画面ウィジェット + Live Activity（ロック画面/Dynamic Island/StandBy表示、40本バー）
3. `Shared`（両ターゲット共有コード）: TimerEngine（状態機械）、共有ストア、Attributes定義

## 制約・未検証事項
- この開発環境は Linux で Xcode / Swift が無い。**ビルド検証はここでは不可能**。コードとプロジェクト定義（.xcodeproj もしくは XcodeGen の project.yml）の生成までがこの環境での成果物
- 実機ビルド・署名・実機確認は Mac + Xcode 26 + ユーザーの Apple ID（署名）が必要
- App Group / Live Activity は Capability 設定が必要（project 定義に entitlements を含めること）

## v1 の完成条件
- [ ] 3モードが本体アプリで動作する状態機械（Shared/TimerEngine, 単体テスト可能な純粋ロジックとして分離）
- [ ] 40本バー + LCD数字のメイン画面（HTML版の配色: 地 #f5f5f2 / LCD #d1d9c3 / 濃緑 #354330 を踏襲）
- [ ] プリセット・±調整・設定永続化
- [ ] Widget Extension: ウィジェット + Live Activity（ロック/Dynamic Island/StandBy）
- [ ] AlarmKit 連携（カウントダウン/インターバル）と未許可時フォールバック通知
- [ ] Xcode プロジェクト定義と README（Macでの開き方・署名手順・未検証である旨）
