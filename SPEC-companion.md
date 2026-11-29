# SPEC: Sill iOS フォーク「コンパニオンモード（入力専用）」

作成: 2026-11-29 / 対象リポジトリ: Saffsanity/sill（Apache-2.0）main @22ab5a3e、ブランチ `companion-mode`
Mac側ホストは公式 Sill for Mac 0.6.2 を無改造で使う。**Mac側・プロトコル（Sources/StreamProtocol）の変更は禁止。**

## 目的（3モード）
- A: iPad mini＝画面（通常のSillクライアント）、iPhone＝横持ちでトラックパッド＋キーボード専用端末として同時接続し、同じMacを操作する
- B: iPad単体（従来どおり）／ C: iPhone単体（従来どおり）— コンパニオンOFF時は現行挙動を一切変えない

## 前提（調査済みの事実）
- Macホストは複数クライアント同時接続が前提：映像は全接続へ broadcast、入力は最後に送った端末がポインタを握り（PointerControl）、押下キーは端末ごとに管理される
- 映像ストリームは1本共有で、viewport（kind 9）は「最後に送った端末が勝ち」→ 通常クライアントが2台繋ぐと仮想ディスプレイ／ウィンドウサイズを奪い合う。これがコンパニオン側が viewport を送らない理由
- 入力は kind 8（InputEvent: pointer/scroll/text/key、座標はフレーム比0〜1）、ジェスチャは kind 28。相対トラックパッド（TrackpadView）は映像なしでも座標系が成立する
- 日本語入力は端末側で変換・確定したテキストを kind 8 の .text で送る方式（InputOverlayView + TextComposition）

## 実装要件

### 1. モードの入口
- 「This iPhone / This iPad」設定に相当する場所に `Input-only companion mode` トグル（既定OFF、永続化）を追加
- ONのとき、接続先Macをタップするとコンパニオンセッションとして接続し、StreamScreen の代わりに CompanionScreen を表示する
- ペアリング／Remote Access（Tailscale経由）／再接続は既存の仕組みをそのまま使う

### 2. コンパニオンセッションの送信規則（最重要・ゲート対象）
コンパニオンモードでは次を**絶対に送らない**：
- kind 6 selectSource（接続時の自動Desktop選択を含む。StreamClient の windowList 受信時の自動選択パスを必ず特定して抑止する）
- kind 9 viewport
- kind 17 changeSettings / kind 15 windowCommand / kind 25・27 メニュー系 / kind 32 clipboard（購読も送信もしない）/ kind 47 nextDisplay
送ってよいのは：kind 23 hello（ただし audio は nil＝コーデックを名乗らない。これでホストは音声を送らない）、kind 8 input、kind 28 gesture、kind 10 ping、kind 12 clientStats

### 3. 受信側
- kind 0/1（映像フレーム）と kind 43（音声）はデコードせず即ドロップ（帯域は自宅Wi-Fi前提で許容）
- kind 2 windowList は受ける：現在のアクティブソース（Desktop／ウィンドウタイトル／なし）をヘッダー表示に使う
- kind 26 macPointer は受ける：トラックパッドの anchor（PadCursor の feed）に使う

### 4. CompanionScreen のUI
- 横持ちが主形態：
  - キーボード非表示時：左 約46%＝トラックパッド（既存 Trackpad / TrackpadSurface を再利用、verticalSpan は既存方式）、右＝キー行（esc, tab, ctrl, opt, cmd, shift のラッチ付き、矢印キー）＋ Keyboard 表示ボタン ＋ 切断ボタン
  - キーボード表示時：iOSキーボードが下部を占有するので、キーボードに隠れない上部領域にトラックパッド（左）とキー行（右）を圧縮配置する。キーボードフレーム通知でレイアウトを切り替える
- 縦持ち：上半分トラックパッド、下半分キー行＋Keyboardボタン（映像なし版の縦レイアウト）
- ヘッダー：接続状態とアクティブソース名をテキスト表示。映像の代わりに、macPointer の位置を小さな矩形内に点で示すミニプレビューを置く（任意だが安価なら入れる）
- キーボード入力は既存 InputOverlayView の UITextInput 機構（日本語変換・確定テキスト送信、ハードウェアキーボード対応）を再利用する。first responder 管理は既存 InputOverlayProxy の流儀に従う。InputOverlayView 自体はタッチを受けない置き方にする（トラックパッドと競合させない）

### 5. アプリ識別子
- iOSターゲットの bundle identifier を `dev.nya3neko2.sillcompanion` に変更し、表示名を `Sill Companion` にする（本人の個人開発として実機に入れるため。新bundle＝新しい端末鍵になるので、初回はMacの前で再ペアリングが必要——これは想定内）
- 署名は自動署名・本人のチームが選ばれた状態でビルドできること（チームIDの直書きはしない）

## 受け入れ条件
1. `xcodebuild` で iOS Simulator 向け Debug ビルドが成功する（CODE_SIGNING_ALLOWED=NO で可）。前提としてリポジトリ要求の Xcode 27 / iOS 27.1 SDK を確認し、mini の環境で満たせない場合は作業を止めてその旨を報告する（SDKガードの改変で回避しない）
2. grep ゲート：コンパニオンモードのコードパスから上記「送らない」kind の送信箇所に到達できないことを、送信箇所の列挙で説明できる
3. 既存の純粋チェック（Tests/checks/run-all.sh）が通る（通らないものがあればベースラインでも落ちるかを確認して切り分ける）
4. コンパニオンOFF時の既存画面・挙動に差分がない（StreamScreen 系の変更はモード分岐の追加に限る）
5. ブランチ `companion-mode` にコミットする。push はしない。Mac側（Sources/SillHost, SillMenuBar）と StreamProtocol には一切触らない

## 範囲外（v1ではやらない）
- Macホストの改修（入力専用端末を「表示クライアント数」に数えない等）
- 映像帯域の節約（ホスト側で入力専用へフレームを送らない最適化）
- App Store / TestFlight 配信
