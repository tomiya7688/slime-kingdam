# スライムの王国 (Slime Kingdom)

`docs/game-design.md` に基づいて実装した、Godot 4.8（GDScript）製の不思議のダンジョン型RPGです。  
王冠を被ったスライム王として仲間を増やし、王国施設を運営しながら30個以上のダンジョンおよび無限ダンジョン `dimentia` を攻略します。

## 開発環境のセットアップ

```bash
./scripts/setup_dev_env.sh
```

- Godot `4.8-stable` Linux バイナリを `~/.local/bin/godot`（`godot4` シンボリックリンク付き）に配置します。
- `--with-export-templates` を付与すると、Windows / Linux / Android 向けエクスポートテンプレートもダウンロードします。

## 起動方法

```bash
godot --path .
```

## 自動テストの実行

```bash
godot --headless --import
godot --headless -s res://tests/test_runner.gd
```

## 操作方法（Windows / Linux / Android タッチ対応）

- **移動 / 攻撃 / 位置交換**: 矢印キー / `WASD` / 画面右の方向パッド
- **待機**: `.` / `Space` / パッド中央
- **技**: `F` / 「技」ボタン
- **拾う**: `G` / 「拾う」ボタン
- **投擲（未知アイテムも運搬役へ受け渡し可）**: `T` → 方向入力（「投擲:1個/まとめ」切替対応）
- **王様の頭上スロット選択（最大3枠）**: `1` / `2` / `3`
- **アイテム使用（やくそう / 聖霊の雫 / 帰還の結晶）**: `U`
- **足元に置く**: `X`
- **階段昇降 / 施設・ランドマーク調査 / 王国帰還**: `E` / `Enter`
- **演出スキップ**: `Tab` / 「演出スキップ」ボタン
- **視点切替（前後左右 / 上俯瞰 / 下仰視）**: `V` / 上部バー「視点」ドロップダウン
- **6面ドット絵図鑑・工房**: 右メニュー「6面ドット図鑑・工房」（16×16上限強制・内蔵編集対応）
- **マップ直接操作**: クリック / タップで移動・攻撃・投擲・調査

## ドット絵制作パイプライン（Hyper Dot Editor 連携）

- [`scripts/build_dot_assets.py`](scripts/build_dot_assets.py) から `tomiya7688/dot_editor` の Rust CLI (`pixel-cli`) を呼び出し、**最大辺16px・総画素数256px（強制ドット絵上限）** で全274枚の `dtEd` チャンク付きPNGを生成します。
- ユニット19種・アイテム14種・施設/ランドマーク11種はすべて **前後左右上下の6方向ビュー**（`front`/`back`/`left`/`right`/`top`/`bottom`）を持ち、[`DotSpriteRegistry`](src/ui/dot_sprite_registry.gd) が起動時に `dtEd` チャンクと画素数上限を検証します。
- 制作ルールとノウハウは [`docs/dot-art-guidelines.md`](docs/dot-art-guidelines.md) に蓄積します。

```bash
python3 scripts/build_dot_assets.py
```

## BGM・効果音パイプライン

- [`scripts/build_audio_assets.py`](scripts/build_audio_assets.py)（Python標準ライブラリのみ・外部ソフト不要）で、ループ対応 BGM 5曲（`kingdom`, `dungeon_meadow`, `dungeon_deep`, `dungeon_dimentia`, `game_over`）と効果音 14種を `22050Hz / 16bit mono WAV` で生成します。
- [`AudioManager`](src/audio/audio_manager.gd) がエリア別 BGM 切替・SFX プール再生・ミュート（上部バー `音:ON/OFF`）を演出層のみで処理し、§10 の再生速度不変性を保ちます。

```bash
python3 scripts/build_audio_assets.py
```

## 開発者ツール（マップBGM設定 ＆ マップ設計エディタ）

- 右メニュー「開発者ツール」から起動できます。
  - **マップBGM設定**: 王国および全31ダンジョンごとにBGMを割り当て・試聴・既定リセットし、`user://map_audio_config.json`（初期値は [`data/map_audio_config.json`](data/map_audio_config.json)）へ保存できます。
  - **マップ設計・生成確認**: 5種類の自動生成スタイル（`ROOMS` / `CAVERN` / `MAZE` / `ARENA` / `CROSS`）のプレビュー切替、タイル編集、JSON保存、およびそのまま試遊が可能です。`dimentia` では階層ごとに生成スタイルが切り替わり、単調さを防ぎます。

## 実装済み確定仕様一覧

- **§1–3**: 王冠を被ったスライム王、自国施設Lv1〜5増築・民家居住ボーナス（最大HP増加＆全回復）・訓練所EXP育成・王様の労働ミニゲーム4種（農場・鉱山・木こり・鍛冶合成）、施設配置優先の同行判定（民家居住は同行可）
- **§4**: マップ・階層移動時に王様から出現し、1マス移動ごとに同行スライムが1体ずつ出現（極端な過密時のみ重複許容）
- **§5–6**: 王様死亡時は前回セーブから再開、仲間死亡の永久ロスト、一度限り(`UNIQUE`)/有限(`FINITE`)/無制限(`UNLIMITED`)の入手履歴管理、色×種族別の習得技
- **§9–12**: 決定論的ターン処理と視覚座標補間演出の分離による通常/早送り/スキップの結果完全一致、危険時の早送り自動停止オプション、集団戦術4種（バランス/積極/護衛/整列）、マップ・階層別の敵強度と経験値
- **§13–14**: 素材収集クエスト（全8種）、特殊ドロップ限定(`magic_crystal`)・クエスト限定(`royal_crest`)・購入限定(`catalyst`)・合成限定(`magic_alloy`, `elixir_drop`)の入手経路ガード
- **§15–18**: 固定/ランダム混合マップ、王国ランドマーク（王座・掲示板・倉庫・軍団広場）、頭上アイテム運搬＆スタック上限、王様初期1枠（クエスト報酬で最大3枠）・運搬1枠・非運搬0枠、帰還時既知登録と既知アイテム限定自動拾得
- **§19–21**: 双方向階段と生存同行全員移動・帰還、冒険中の階層状態保持と帰国後再生成、固定ダンジョンの固定出現(`FIXED_ONCE`)/再出現(`RESPAWN_ON_REENTRY`)区別
- **§22–25**: 全30ダンジョン＋無限ダンジョン `dimentia`（敵Lv = 階層÷2、帰還の結晶で帰還）、味方Lv99上限、スライム系討伐時の確率加入（`min(敵Lv, 99)` 引き継ぎ・隊列最後尾追加）、非スライム系敵
- **§26–28**: 仮想スクロールによる1000体規模軍団管理（名前・種族検索、複合フィルター、独立表示ソート、複数選択、一括編成変更、編成プリセット1〜3）、自律整列・空きマス優先すれ違い・幅1マス通路での位置交換(Swap)・階段移動時の即時整列
