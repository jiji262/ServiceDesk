#!/bin/zsh
set -eu
cd "${0:A:h}"
./build.sh --public
stage=$(mktemp -d .build/dmg.XXXXXXXX)
trap 'rm -f "$stage/Applications"; rm -r "$stage"' EXIT
cp -R '.build/public-release/后台服务台.app' "$stage/"
ln -s /Applications "$stage/Applications"
image=".build/ServiceDesk-$(uname -m).dmg"
hdiutil create -ov -srcfolder "$stage" -volname ServiceDesk -format UDZO "$image"
hdiutil verify "$image"
