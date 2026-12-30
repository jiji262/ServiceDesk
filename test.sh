#!/bin/zsh
set -eu
cd "${0:A:h}"
profile=Profile.swift
if [[ ${1:-} != --public && -f Local/Profile.swift ]]; then profile=Local/Profile.swift; fi
if [[ ! -x "$HOME/.local/bin/with-test-service" ]]; then
    print -u2 "托管集成测试需要启动工具，请先运行 ./Tools/with-test-service/install.sh"
    exit 1
fi
mkdir -p .build
ui=(UI/*.swift)
check=.build/check-services
if [[ ${1:-} == --public ]]; then check+=-public; fi
/usr/bin/swiftc -j 3 -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
    "$profile" Core/*.swift ${ui:#UI/App.swift} Tests/*.swift -o "$check"
"$check" --lifecycle
