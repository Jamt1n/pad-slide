#!/bin/sh
# Builds ../dist/PadSlide-<version>-windows.zip on a Mac (needs `brew install mingw-w64` and the Rust target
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
export RUSTFLAGS="-C target-feature=+crt-static --remap-path-prefix=$HOME=~" # keeps the user name out of the exe
cargo build -q --release --target x86_64-pc-windows-gnu "$@"
# With arguments (such as --features fake) this is a test build, which must not be handed out.
[ $# -eq 0 ] || exit 0
V=$(sed -n 's/^version = "\(.*\)\.0"$/\1/p' Cargo.toml)
D=target/PadSlide; mkdir -p "$D"; cp target/x86_64-pc-windows-gnu/release/padslide.exe "$D/PadSlide.exe"; cp Guide.txt 使用说明.txt "$D/"
Z="../dist/PadSlide-$V-windows.zip"; [ ! -f "$Z" ] || mv "$Z" target/previous.zip
# Python's zip marks names as UTF-8, so Windows shows the Chinese file name correctly.
python3 -c 'import sys,zipfile
z=zipfile.ZipFile(sys.argv[1],"w",zipfile.ZIP_DEFLATED)
for f in ("PadSlide.exe","Guide.txt","使用说明.txt"): z.write("target/PadSlide/"+f,"PadSlide/"+f)
for f in ("BlueShare-LICENSE.txt","BlueShare-NOTICE.txt","windows-ble-hid-LICENSE.txt"): z.write("../licenses/"+f,"PadSlide/licenses/"+f)
z.write("../LICENSE","PadSlide/licenses/PadSlide-LICENSE.txt")' "$Z"
ls -l "$Z"
