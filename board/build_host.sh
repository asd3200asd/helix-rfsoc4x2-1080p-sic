#!/usr/bin/env bash
# Compile the two host programs on the board (README step 3).  Run it on the board, any time after the files were copied.
set -euo pipefail
W=/home/xilinx/claude_nlsg_20261110
[ "$(cd "$(dirname "$0")" && pwd)" = "$W" ] || { echo "STOP: the files must be in $W"; exit 1; }
for c in gcc g++ cmake make; do command -v $c > /dev/null || { echo "STOP: $c is missing (README step 2)"; exit 1; }; done
cd $W; gcc -O2 -shared -fPIC nl_bridge_core.c -o libnlbridge.so
cd host; cmake -S src -B build; cmake --build build --target HELIX
g++ -O3 -std=c++17 src/examples/fdx_bidi_claude.cpp src/examples/helpers.cpp build/libHELIX.a -pthread -o build/fdx_bidi_claude
echo BUILD_OK
