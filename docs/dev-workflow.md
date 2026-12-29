# 開発ワークフロー・設計ルール (`slime-kingdam`)

このドキュメントは、毎回の開発サイクルを **高品質・最小手戻り・大きな前進** で回すための運用指針です。

## 1. 開発サイクル
1. 関連ファイルだけを読み、設計をテーブル／データ駆動に寄せて重複コードを減らす。
2. 機能・データ・テストを1バッチでまとめて実装する。
3. `./scripts/verify_all.sh` で以下を一括検証する。
   - 全固定マップJSONの構造・歩行可能性チェック
   - `godot --headless --import`
   - `godot --headless -s res://tests/test_runner.gd`
   - `xvfb-run` による起動スモーク（スクリプトエラー0）
4. 検証 통과後に `origin/main` へコミット＆プッシュする。

## 2. アーキテクチャ不変条件
- **データ駆動優先**: 固定マップ (`data/fixed_maps/`)、BGM割り当て (`data/map_audio_config.json`)、施設内装対応表は辞書・JSONで管理し、個別分岐を増やさない。
- **演出層分離 (§10)**: `MapRenderer`（ぽよぽよ伸縮・HPバー・技FX・王冠きらめき）と `AudioManager`（BGM/SFX）はゲームロジックへ副作用を持たせない。`SKIP` 時は変形・遅延演出を無効化する。
- **ドット絵制約**: スプライトは必ず `tomiya7688/dot_editor` (`dtEd` チャンク) 経由で生成し、知見は `docs/dot-art-guidelines.md` に追記する。
- **安全ルール**: 同一ファイルに対して複数の並列編集ツール呼び出しを行わない。

## 3. 優先バックログ（上から順に着手）
- [x] 固定マップのイベントトリガー（会話碑文・宝箱・once永続化・JSONバリデーション・GUIブラシ）
- [x] 軍団・施設運営の自動バランス調整ログ（`scripts/sim_balance.gd`、`verify_all.sh` 統合）
- [x] UIレイアウトのモバイルセーフエリア対応（`DisplayServer.get_display_safe_area()`）
- [ ] エクスポートビルド検証（Linux/Windows/Android、`./scripts/setup_dev_env.sh --with-export-templates`）
