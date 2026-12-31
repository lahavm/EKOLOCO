#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
FFI_DIR="${ROOT_DIR}/eko-ffi"
OUT_DIR="${FFI_DIR}/lib"

mkdir -p "${OUT_DIR}"

echo "Building eko-ffi static library (release)..."
cargo build --manifest-path "${FFI_DIR}/Cargo.toml" --release

cp "${FFI_DIR}/target/release/libeko_ffi.a" "${OUT_DIR}/libeko_ffi.a"
echo "Done: ${OUT_DIR}/libeko_ffi.a"
