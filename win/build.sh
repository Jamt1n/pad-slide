#!/bin/sh
# Builds ../dist/PadSlide-<version>-windows.exe on a Mac (needs `brew install mingw-w64` and the Rust target
# x86_64-pc-windows-gnu). First checks that the logic matches the Mac version, using sessions recorded by ../mac.
set -eu
cd "$(dirname "$0")"
[ -x ../mac/build/tests ] && [ -f ../mac/build/icon_256.png ] || { echo "run ../mac/build.sh first"; exit 1; }
mkdir -p target ../dist
../mac/build/tests --trace target/trace.txt
python3 - <<'PY'
import struct
sizes=[16,32,48,64,128,256]; data=[open(f'../mac/build/icon_{s}.png','rb').read() for s in sizes]
at=6+16*len(sizes); head=struct.pack('<HHH',0,1,len(sizes))
for s,d in zip(sizes,data): head+=struct.pack('<BBBBHHII',s%256,s%256,0,0,1,32,len(d),at); at+=len(d)
open('target/padslide.ico','wb').write(head+b''.join(data))
PY
cargo test -q --lib
export RUSTFLAGS="-C target-feature=+crt-static"
cargo build -q --release --target x86_64-pc-windows-gnu "$@"
