# Cardiopulmonary & PV-Loop Simulator

時間変化するエラスタンスモデル（Time-Varying Elastance Model）を用いた、**体循環・肺循環・両心室（左室/右室）・心臓弁**を統合した血行動態シミュレーターです。  
用途に応じて、**単一HTML/Canvas版**、**Go + WebSocketストリーミングバックエンド**、**SwiftUI + Apple Charts iOSアプリ**（および初期の3言語Windkessel実装）をまとめています。

---

## 主な特徴

- **4コンパートメント閉鎖循環モデル**: 左心室・右心室・体循環（動脈/静脈）・肺循環（動脈/静脈）を質量保存則で結合
- **逆流防止弁モデル**: 僧帽弁・大動脈弁・三尖弁・肺動脈弁を圧較差に応じたダイオードとして近似
- **リアルタイム可視化**:
  - 圧波形（大動脈圧 `pSA`、左室圧 `pLV`、肺動脈圧 `pPA`）
  - 左室圧容積ループ（PV Loop）と ESPVR 参照線
  - 血行動態指標（SBP/DBP、PAP、SV、CO、EF）
- **病態プリセット & パラメータ操作**:
  - 正常（Normal）、収縮不全・心不全（HFrEF）、高血圧（HTN）、出血性ショック、肺高血圧症（PH）
  - HR、Emax LV、SVR、PVR、有効循環血液量をリアルタイム調整

---

## ディレクトリ構成（想定例）

```text
.
├── README.md
├── web/
│   └── circulation_sim.html          # ブラウザ単体動作版 (HTML/Canvas)
├── server/
│   ├── go.mod                        # Go 1.22 + gorilla/websocket
│   └── main.go                       # WebSocketストリーミング & 数値積分エンジン
├── ios/
│   ├── CardiopulmonaryEngine.swift   # @Observable 物理演算エンジン
│   └── CirculationChartView.swift    # SwiftUI + Apple Charts 画面
└── prototypes/                       # 初期の2要素Windkessel版（JS / Go / Swift）
```

---

## クイックスタート

### 1. ブラウザ単体版（HTML / Canvas）
1. ブラウザ版HTMLを `web/circulation_sim.html` として保存します。
2. ブラウザで直接開きます（外部依存なし）。

### 2. Go WebSocket バックエンド
```bash
cd server
go mod tidy
go run main.go
```
- エンドポイント: `ws://localhost:8080/ws`
- 配信間隔: 約25msごと（内部積分 `dt = 0.0005s` × 50ステップ）

#### WebSocket メッセージ仕様
- **Client → Server（制御メッセージ）**
  - プリセット適用:
    ```json
    { "type": "preset", "name": "hf" }
    ```
  - パラメータ更新（任意項目）:
    ```json
    { "type": "params", "hr": 90, "emaxLV": 2.2, "svr": 1.2, "pvr": 0.2, "vol": 1300 }
    ```
- **Server → Client（配信ペイロード）**
  - `sample`（`t`, `pLV`, `pSA`, `pPA`, `vLV`）、`emaxLV`、`v0`、および算出指標（`sbp`, `dbp`, `spap`, `dpap`, `sv`, `co`, `ef`）をJSONで送信します。

### 3. iOS ネイティブ版（SwiftUI + Apple Charts）
1. Xcode で iOS 17+ ターゲットの SwiftUI プロジェクトを作成します。
2. `CardiopulmonaryEngine.swift` と `CirculationChartView.swift` をプロジェクトに追加します。
3. `CirculationChartView()` をルートビューとして表示して実行します。

---

## 実装上の注意点・セキュリティ

- **WebSocket Origin検証**: サンプルの `upgrader.CheckOrigin` は開発用のため全許可になっています。公開環境では許可オリジンを制限し、Ping/Pongや切断処理を強化してください。
- **チャート描画の最適化**: Apple Charts では PV ループの履歴点数を増やしすぎると再描画コストが上がり、ループの始点・終点が直線で繋がりやすくなります。心拍数に応じて適切なウィンドウ長を維持してください。
- **教育・研究用途**: 本シミュレーターは生理学・数値計算の可視化を目的とした数理モデルであり、医療機器や臨床判断・診断用途には使用できません。

---

## 今後の拡張案

- `URLSessionWebSocketTask` による SwiftUI クライアントからの Go サーバー接続
- 弁膜症（大動脈弁狭窄・僧帽弁閉鎖不全）の抵抗/逆流モデル追加
- オイラー法からルンゲ＝クッタ法（RK4）への置換による高負荷時の数値安定性向上
