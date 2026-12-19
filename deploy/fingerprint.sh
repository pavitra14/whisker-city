#!/bin/sh
# Gives the web build's files names that change with every build (nt-<id>.js, .wasm, .pck, worklets, icons),
# so a CDN or browser can never serve a cached engine or game file from an older build. index.html keeps
# its name and is sent with no-cache. Usage: fingerprint.sh /path/to/web
set -eu
cd "$1"
id="$(date -u +%Y%m%d%H%M%S)"
for f in index.*; do
  [ "$f" = "index.html" ] && continue
  mv "$f" "nt-$id.${f#index.}"
done
sed -i "s/index\.\([a-zA-Z.-]*\)/nt-$id.\1/g; s/\"executable\":\"index\"/\"executable\":\"nt-$id\"/" index.html
sed -i "s/nt-$id\.html/index.html/g" index.html
ls -la
