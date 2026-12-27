#!/usr/bin/env bash
# Phase 1–4 NØRD Update hardened daemon + CLI IPC test suite
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec "${REPO_DIR}/tests/test-redteam-sentinel.sh"
