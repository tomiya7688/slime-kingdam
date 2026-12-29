# ドット絵制作ルール・ノウハウ蓄積（Hyper Dot Editor 連携）

## 確定ルール
- キャラクター・アイテム・施設・タイルのドット絵は、必ず **`tomiya7688/dot_editor`（`pixel-cli` / Godot アドオン）** を通して制作する。
- **強制画素数上限**: 最大辺 `16px`、総画素数 `256px`（ユニット・施設・タイルは `16×16 = 256px`、頭上アイテムは `12×12 = 144px`）。
- 出力PNGには **`dtEd` チャンク（`format_version: 1`）** を必須とし、[`DotSpriteRegistry`](../src/ui/dot_sprite_registry.gd) で起動時に検証する。
- RPGで必要な全6方向ビュー（`front` 前 / `back` 後 / `left` 左 / `right` 右 / `top` 上 / `bottom` 下）を必ず揃える。

## 再生成コマンド
```bash
python3 scripts/build_dot_assets.py
```
- 代表サンプルとして王様（`king_slime`）の6方向 `dot_editor` JSON v2 プロジェクトを `assets/dot_projects/king_slime/` に保存している。

## 描画ノウハウ（フィードバック蓄積欄）
- 左上光源を基準に `hi / mid / dk` の3段階シェーディング＋自動1pxアウトラインを入れる。
- `left` / `right` は単なる左右反転にせず、左上ハイライトを維持しつつ目・尾・装備位置を非対称に配置する。
- `back` は目を描かず、背中の装備（運搬木箱・マント・剣盾の表裏）と陰影帯で背面であることを明確化する。
- `top`（俯瞰）と `bottom`（仰視）は円形シルエットをベースに頭頂装飾・接地底面リング・奥に覗く装備先端を描き分ける。
- （※ユーザーからの指摘があれば随時ここに追記する）
