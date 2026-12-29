#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
GODOT="${GODOT:-$HOME/.local/bin/godot}"

echo "[1/4] Validating fixed map JSON files..."
python3 - <<'PY'
import glob, json, sys

files = sorted(glob.glob("data/fixed_maps/*.json"))
if not files:
    print("ERROR: No fixed map JSON files found", file=sys.stderr)
    sys.exit(1)

errors = 0
for path in files:
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    w, h = int(data.get("width", 0)), int(data.get("height", 0))
    tiles = data.get("tiles", [])
    if len(tiles) != w * h:
        print(f"ERROR {path}: tiles len {len(tiles)} != {w}*{h}")
        errors += 1
    cat = data.get("category", "")
    if cat not in ("town", "facility", "story", "fixed_dungeon"):
        print(f"ERROR {path}: invalid category '{cat}'")
        errors += 1
    sp = data.get("spawn_pos", [-1, -1])
    if 0 <= sp[0] < w and 0 <= sp[1] < h:
        if tiles[sp[1] * w + sp[0]] == 1:
            print(f"ERROR {path}: spawn_pos {sp} is a wall")
            errors += 1
    else:
        print(f"ERROR {path}: spawn_pos {sp} out of bounds")
        errors += 1
    for ev in data.get("events", []):
        ep = ev.get("pos", [-1, -1])
        if not (0 <= ep[0] < w and 0 <= ep[1] < h):
            print(f"ERROR {path}: event pos {ep} out of bounds")
            errors += 1
        if ev.get("kind", "") not in ("dialogue", "chest"):
            print(f"ERROR {path}: invalid event kind '{ev.get('kind')}'")
            errors += 1

print(f"Checked {len(files)} fixed map JSONs (errors={errors})")
sys.exit(1 if errors else 0)
PY

echo "[2/4] Running Godot headless import..."
"$GODOT" --headless --import >/dev/null

echo "[3/5] Running headless unit tests..."
"$GODOT" --headless -s res://tests/test_runner.gd

echo "[4/5] Running balance simulation..."
"$GODOT" --headless -s res://scripts/sim_balance.gd

echo "[5/5] Running OpenGL3 smoke check under xvfb..."
xvfb-run -a "$GODOT" --rendering-driver opengl3 --quit-after 5 >/tmp/slime_smoke.log 2>&1 || {
  cat /tmp/slime_smoke.log
  exit 1
}
if rg -n "SCRIPT ERROR|Parse Error" /tmp/slime_smoke.log; then
  echo "ERROR: Script error detected during smoke check!"
  exit 1
fi
echo "ALL CHECKS PASSED."
