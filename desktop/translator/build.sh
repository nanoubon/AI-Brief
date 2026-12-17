#!/bin/sh
# Builds the Swift translation sidecar where Tauri's externalBin expects it.
set -e
cd "$(dirname "$0")"
OUT=../app/src-tauri/binaries
mkdir -p "$OUT"
swiftc -O main.swift -o "$OUT/translator-aarch64-apple-darwin"
