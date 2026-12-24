#!/bin/sh
# Makes a release of the version in ./VERSION:   sh release.sh NOTES.md            builds and checks everything
#                                                sh release.sh NOTES.md --publish  then also puts it on GitHub
# It builds from a clean copy of the last commit, so nothing that is only on this computer gets in.
set -eu
cd "$(dirname "$0")"
stop() { echo "stopped: $*" >&2; exit 1; }
NOTES=${1:?which file has the release notes?}; PUBLISH=${2:-}
V=$(cat VERSION); TAG=v$V; REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
[ -s "$NOTES" ] || stop "$NOTES is empty"
[ -z "$(git status --porcelain)" ] || stop "there are changes that are not committed"
git fetch -q origin main --tags
[ -z "$(git tag -l "$TAG")" ] || stop "$TAG exists already; change VERSION"
git merge-base --is-ancestor origin/main HEAD || stop "main on GitHub has commits that are missing here"
CERT=$(security find-identity -p codesigning | awk '/"PadSlide Release"/ {print $2; exit}')
[ -n "$CERT" ] || stop "the release certificate is missing; see mac/certificate.sh"

T=$(mktemp -d); trap 'hdiutil detach -quiet "$T/disk" 2>/dev/null || true; echo "files are in $T"' EXIT

# Personal content: this computer's names and addresses, and the words in ~/.config/padslide/private-words (one per line).
{ id -un; id -F; scutil --get ComputerName; scutil --get LocalHostName; git config --global user.name; git config --global user.email
  security find-identity -p codesigning | sed -n 's/.*"Apple Development: \([^ ]*\) .*/\1/p'
  system_profiler SPBluetoothDataType -json | python3 -c 'import json,sys
for c in json.load(sys.stdin)["SPBluetoothDataType"]:
    for k in ("device_connected","device_not_connected"):
        for d in c.get(k,[]): print(*d,sep="\n")'
  cat ~/.config/padslide/private-words; } 2>/dev/null | awk 'length($0) > 3' | grep -vixF "${REPO%%/*}" | sort -u > "$T/private"
scan() { # name, file with text
  if grep -aniF -f "$T/private" "$2" > "$T/hits"; then echo "personal content in $1:" >&2; cut -c1-160 "$T/hits" | head >&2; stop "nothing was published"; fi; }
git grep -hI "" HEAD > "$T/files"; scan "the files" "$T/files"
git log --format='%an %ae %cn %ce%n%B' origin/main..HEAD > "$T/log"; scan "the commits" "$T/log"
scan "the release notes" "$NOTES"

git clone -q --no-hardlinks . "$T/copy"
(cd "$T/copy"; SIGN_ID=$CERT sh mac/build.sh dmg; sh win/build.sh) > "$T/build.log" 2>&1 || { tail -20 "$T/build.log" >&2; stop "the build failed"; }
DMG=$T/copy/dist/PadSlide-$V-mac.dmg; ZIP=$T/copy/dist/PadSlide-$V-windows.zip

mkdir "$T/disk" "$T/win"; hdiutil attach -quiet -nobrowse -readonly -mountpoint "$T/disk" "$DMG"; unzip -q "$ZIP" -d "$T/win"
APP=$T/disk/PadSlide.app
codesign --verify --strict --all-architectures -R="identifier \"local.padslide.app\" and certificate leaf = H\"$CERT\"" "$APP" || stop "the Mac app is not signed with the release certificate"
[ "$(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString)" = "$V" ] || stop "the Mac app has another version"
[ "$(lipo -archs "$APP/Contents/MacOS/PadSlide")" = "x86_64 arm64" ] || stop "the Mac app is not for both kinds of Mac"
grep -aqF "$(printf %s "$V" | iconv -t UTF-16LE)" "$T/win/PadSlide/PadSlide.exe" || stop "the Windows program has another version"
find "$T/disk" "$T/win" -type f ! -name .DS_Store -exec sh -c 'for f; do echo "== ${f##*/}"; cat "$f"; echo; iconv -c -f UTF-16LE -t UTF-8 "$f" 2>/dev/null || true; done' _ {} + > "$T/packages"
codesign -dvv "$APP" 2>> "$T/packages"; scan "the packages" "$T/packages"

echo; echo "$TAG for $REPO, $(git rev-list --count origin/main..HEAD) new commits, $(wc -l < "$T/private" | tr -d ' ') private words looked for and not found"
shasum -a 256 "$DMG" "$ZIP" | sed "s|$T/copy/||"
[ "$PUBLISH" = --publish ] || { echo "Checked, not published. Add --publish to put it on GitHub."; exit 0; }

git push origin HEAD:main
gh release create "$TAG" "$DMG" "$ZIP" --repo "$REPO" --target "$(git rev-parse HEAD)" --title "PadSlide $V" --notes-file "$NOTES"
# What people download has to be what was checked.
mkdir "$T/back"; gh release download "$TAG" --repo "$REPO" --dir "$T/back"
cmp "$DMG" "$T/back/${DMG##*/}"; cmp "$ZIP" "$T/back/${ZIP##*/}"
[ "$(gh api "repos/$REPO/releases/latest" --jq .tag_name)" = "$TAG" ] || stop "$TAG is up, but GitHub does not call it the latest"
echo "$TAG is published, and the app will find it"
