#!/bin/zsh
set -eu
cd "${0:A:h}"
profile=Profile.swift
if [[ -f Local/Profile.swift ]]; then profile=Local/Profile.swift; fi
if [[ ! -x "$HOME/.local/bin/with-test-service" ]]; then
    print -u2 "托管集成测试需要启动工具，请先运行 ./Tools/with-test-service/install.sh"
    exit 1
fi
mkdir -p .build
/usr/bin/swiftc -j 3 -parse-as-library "$profile" Core/*.swift Tests/*.swift -o .build/check-services
.build/check-services --lifecycle
