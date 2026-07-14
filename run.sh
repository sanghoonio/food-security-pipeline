#!/usr/bin/env bash
set -euo pipefail

# Pipeline runner. Thin wrapper around scripts/run_pipeline.R so the pipeline can
# be launched the same way as the reference pipeline.
#
# Usage:
#   ./run.sh                     # uses ./config.yaml, runs all sources
#   ./run.sh config.yaml         # explicit config
#   ./run.sh config.yaml weather # one source: weather | prices | ipc

CONFIG="${1:-config.yaml}"
STEP="${2:-all}"

if [ ! -f "$CONFIG" ]; then
  echo "ERROR: config file not found: $CONFIG" >&2
  exit 1
fi

# Resolve repo dir so the pipeline can be invoked from any working directory.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="$(cd "$(dirname "$CONFIG")" && pwd)/$(basename "$CONFIG")"

Rscript "${SCRIPT_DIR}/scripts/run_pipeline.R" --config "$CONFIG" --step "$STEP"
