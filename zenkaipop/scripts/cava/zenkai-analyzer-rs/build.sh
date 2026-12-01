#!/usr/bin/env bash
# Builds the zero-dependency Rust audio analyzer into scripts/cava/zenkai-analyzer.
set -euo pipefail
cd "$(dirname "$0")"
cargo build --release
cp -f target/release/zenkai-analyzer ../zenkai-analyzer
chmod +x ../zenkai-analyzer
echo "Built $(ls -lh ../zenkai-analyzer | awk '{print $5, $9}')"
