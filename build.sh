#!/bin/zsh
set -eu
cd "${0:A:h}"
profile=Profile.swift
if [[ -f Local/Profile.swift ]]; then profile=Local/Profile.swift; fi
app=".build/后台服务台.app"
contents="$app/Contents"
icons=".build/ServiceDesk.iconset"
mkdir -p "$contents/MacOS" "$contents/Resources" "$icons"
/usr/bin/plutil -lint Info.plist
/bin/cp Info.plist "$contents/Info.plist"
if [[ -f Local/BundleIdentifier ]]; then
    /usr/bin/plutil -replace CFBundleIdentifier -string "$(<Local/BundleIdentifier)" "$contents/Info.plist"
fi
/usr/bin/swift Tools/Icon.swift "$icons"
/usr/bin/iconutil --convert icns "$icons" --output "$contents/Resources/ServiceDesk.icns"
/usr/bin/swiftc -j 3 -O -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
    "$profile" Core/*.swift UI/*.swift -o "$contents/MacOS/ServiceDesk"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
echo "$PWD/$app"
if [[ ! -x "$HOME/.local/bin/with-test-service" ]]; then
    print "启用疑似残留和测试托管前，请先运行 ./Tools/with-test-service/install.sh"
fi
