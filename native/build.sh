#!/bin/sh
# Builds the native library for all platforms, on any of them.
#
# Needs python3, zig (for example from: pip install ziglang) and the 3.3 branch of
# https://github.com/godotengine/godot-headers
#
# Usage: ZIG="python3 -m ziglang" ./build.sh path/to/godot-headers
set -e
HEADERS=$(cd "$1" && pwd)
cd "$(dirname "$0")"
ZIG=${ZIG:-zig}
mkdir -p bin

build() {
	$ZIG cc -target "$1" -O2 -s -shared -fPIC -Wall -I"$HEADERS" -o "bin/$2" solution_search.c
}

build x86_64-linux-gnu.2.17 libsolution_search.so
build x86_64-windows-gnu solution_search.dll
build x86_64-macos libsolution_search.x86_64.dylib
build aarch64-macos libsolution_search.arm64.dylib
python3 make_universal.py bin/libsolution_search.dylib \
	bin/libsolution_search.x86_64.dylib bin/libsolution_search.arm64.dylib
rm -f bin/*.pdb bin/*.lib bin/*.x86_64.dylib bin/*.arm64.dylib
