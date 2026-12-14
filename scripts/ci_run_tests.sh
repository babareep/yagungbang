#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="${1:-/workspace}"

echo "=== [1/2] Godot 4 Headless Project Import ==="
godot --headless --path "$PROJECT_DIR" --import --quit

TESTS=(
  "res://scenes/tests/phase1_smoke_test.tscn"
  "res://scenes/tests/phase2_unit_tests.tscn"
  "res://scenes/tests/phase3_gm_tests.tscn"
  "res://scenes/tests/phase4_career_and_events_tests.tscn"
  "res://scenes/tests/phase5_integration_tests.tscn"
  "res://scenes/tests/phase6_upgrades_tests.tscn"
  "res://scenes/tests/phase7_full_playthrough_tests.tscn"
)

echo "=== [2/2] Running Full Headless Test Suite (Phase 1 ~ 7) ==="
for t in "${TESTS[@]}"; do
  echo ">>> Running $t"
  godot --headless --path "$PROJECT_DIR" "$t" 2>&1 | tee /tmp/godot_test.log
  # 스크립트 오류는 종료 코드에 잡히지 않으므로 로그로 실패 처리
  if grep -q "SCRIPT ERROR" /tmp/godot_test.log; then
    echo "SCRIPT ERROR detected in $t"
    exit 1
  fi
done

echo "=== ALL HEADLESS TESTS PASSED ==="
