#!/usr/bin/env bash
# Reusable visual verification runner for Sweet Vinegar Games (macOS / Linux).
# For Windows PowerShell, use tools/visual_verify/verify.ps1.
#
# Example:
#   ./tools/visual_verify/verify.sh --themes=neon,dark,light,custom --mono --crops --assert

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
GODOT_BIN="${GODOT_BIN:-godot}"
RESOLUTION="${VISUAL_VERIFY_RESOLUTION:-390x844}"

exec "${GODOT_BIN}" \
	--path "${REPO_ROOT}" \
	--windowed \
	--resolution "${RESOLUTION}" \
	--audio-driver Dummy \
	res://tools/visual_verify/capture_runner.tscn \
	-- "$@"
