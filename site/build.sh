#!/bin/sh
# Assembles the project page into site/dist, the folder Vercel serves (see
# vercel.json). Vercel runs it on Linux; it also runs on a Mac.
#
# The screenshots stay in docs/screenshots, where the README shows them, and are
# copied in here. The download's size and SHA-256 are read from the zip itself,
# so the page cannot drift from the file it serves.
set -eu

cd "$(dirname "$0")"
OUT=dist
ZIP=download/Wireless-Trackpad.zip

rm -rf "$OUT"
mkdir -p "$OUT/screenshots" "$OUT/download"
cp style.css favicon.svg "$OUT/"
cp -R assets "$OUT/assets"
cp ../docs/screenshots/*.png "$OUT/screenshots/"
cp "$ZIP" "$OUT/download/"

if command -v sha256sum >/dev/null 2>&1; then
    SHA=$(sha256sum "$ZIP" | cut -d' ' -f1)
else
    SHA=$(shasum -a 256 "$ZIP" | cut -d' ' -f1)
fi
SIZE=$(wc -c <"$ZIP" | awk '{ printf "%.1f MB", $1 / 1000000 }')
sed -e "s/{{ZIP_SHA256}}/$SHA/g" -e "s/{{ZIP_SIZE}}/$SIZE/g" index.html >"$OUT/index.html"

# Fail the build, and so the deployment, when the page names a file it does not
# ship or a placeholder was left unfilled. Files named by the page resolve from
# dist; files named by the styles resolve from dist too, since style.css sits
# there; files a script imports resolve from that script's folder.
if grep -q '{{' "$OUT/index.html"; then
    echo "build.sh: unfilled placeholder in index.html" >&2
    exit 1
fi
MISSING=0
check() { # check <file that names it> <path to test>
    if [ ! -f "$2" ]; then
        echo "build.sh: $1 links to ${2#"$OUT"/}, which is not in $OUT" >&2
        MISSING=1
    fi
}
for ref in $(grep -oE '(src|href)="[^"#:?]+"' "$OUT/index.html" | sed -E 's/^(src|href)="//; s/"$//' | sort -u); do
    check index.html "$OUT/$ref"
done
for ref in $(grep -oE 'url\("?[^")]+"?\)' "$OUT/style.css" | sed -E 's/^url\("?//; s/"?\)$//' | sort -u); do
    check style.css "$OUT/$ref"
done
for js in "$OUT"/assets/*.js; do
    [ -f "$js" ] || continue
    for ref in $(grep -oE 'from "\./[^"]+"' "$js" | sed -E 's/^from "\.\///; s/"$//' | sort -u); do
        check "${js#"$OUT"/}" "$(dirname "$js")/$ref"
    done
done
[ "$MISSING" = 0 ] || exit 1

echo "Built $(pwd)/$OUT: download $SIZE, SHA-256 $SHA"
