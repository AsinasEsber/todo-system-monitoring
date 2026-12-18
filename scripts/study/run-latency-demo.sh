#!/usr/bin/env bash
# Run independently of the terminal, with an additional reset on service exit.
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
python="$(command -v python3)"
stamp="$(date +%Y%m%d-%H%M%S)"
state_root="${XDG_STATE_HOME:-$HOME/.local/state}/todo-system-monitoring"
output_dir="${1:-$state_root/latency-$stamp}"
mkdir -p "$output_dir"
output_dir="$(cd "$output_dir" && pwd)"
script="$project_root/scripts/study/latency-demo.py"
unit="todo-study-latency-demo-$stamp"

systemd-run --user --unit "$unit" --collect \
  --property=RuntimeMaxSec=10min --property=TimeoutStopSec=240 \
  --property="ExecStopPost=$python \"$script\" --output \"$output_dir/results.json\" --restore-only" \
  --property="StandardOutput=append:$output_dir/progress.log" \
  --property="StandardError=append:$output_dir/progress.log" \
  --setenv="PATH=$PATH" \
  "$python" "$script" --output "$output_dir/results.json"

printf 'Experiment unit: %s\nProgress log: %s\nResults: %s\n' \
  "$unit" "$output_dir/progress.log" "$output_dir/results.json"
