# マル格闘（maru-fight）

Godot 4.3製の2D対戦格闘ゲーム試作。マル vs 影マル、2本先取・60秒タイマー・KO演出付き。

**▶ ブラウザで遊ぶ: https://adrenaline-aniki.github.io/maru-fight/**

## 遊び方
- **スマホ/タッチ**: 左のバーチャルスティックで移動（上=ジャンプ、下=しゃがみ、相手と反対方向=ガード）、右のボタンで弱攻撃・強攻撃・必殺技（ハート波動）。スティックとボタンは同時押しOK（マルチタッチ対応）
- **キーボード**: A/D（←/→）移動、W（↑）ジャンプ、S（↓）しゃがみ、後ろ入力 or L/C ガード、J/Z 弱、K/X 強、U/V 必殺、R リスタート（試合終了後）
- 必殺技はクールダウン制（マルの頭上の円が満ちたら再使用可）。ガード中はダメージ1に軽減

## 構成
- `main.gd` 1ファイルにゲームロジック・描画・タッチ操作・CPU AIを実装（スプライトはコード描画）
- 効果音は `tools/gen_assets.py` で生成、日本語フォント（Noto Sans JP）はビルド時に取得
- `main` ブランチへpushすると GitHub Actions がWeb書き出しして GitHub Pages へ自動デプロイ

公開URL: https://adrenaline-aniki.github.io/maru-fight/
