# APEX DRIFT (ネイティブ版)

iPhone / iPad / Mac 向けのオリジナル 3D ドリフトレースゲーム。Swift + SwiftUI + RealityKit。
3周して3位以内でゴールすると次のステージが開放されます。コースアウトはなし(両側が壁)。

## 動作環境
- Xcode 16 以降
- iOS / iPadOS 18 以降、macOS 15 以降

## ビルド
1. `ApexDrift.xcodeproj` を Xcode で開く
2. ターゲット ApexDrift → Signing & Capabilities で自分の Team を選ぶ
   (必要なら Bundle Identifier `com.example.apexdrift` を自分のものに変更)
3. 実行先に「My Mac」または接続した iPhone を選んで Run

## 構成
| フォルダ | 内容 |
|---|---|
| `ApexDrift/Core` | コース生成(閉じたスプライン)、レース物理・AI・周回判定、入力 |
| `ApexDrift/Render` | 車体(断面ロフトで生成)、コース・壁・地形・背景物、テクスチャ、カメラと照明 |
| `ApexDrift/Audio` | エンジン音・スキール音・BGM をすべて合成 |
| `ApexDrift/UI` | タイトル、HUD、タッチ操作、結果画面 |
| `Tools` | 物理とコースの調整用プロトタイプ(Node.js)。`node Tools/sim.js` で自動運転の検証 |

3D モデルや画像ファイルは使っておらず、形と質感はすべてコードで生成しています。
後から USDZ の車・コースに差し替えられるよう、描画(Render)と物理(Core)は分けてあります。

## 操作
- iPhone: 左下 ◀▶ ハンドル、右下 DRIFT(押しながら曲がる)、BRAKE。アクセルは自動
- Mac: ←→ / A D ハンドル、Space ドリフト、↓ ブレーキ、↑ アクセル(オートOFF時)、Esc ポーズ、M 音
- ゲームパッド: 左スティック、RT アクセル、LT ブレーキ、RB / B ドリフト
