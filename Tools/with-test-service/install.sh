#!/bin/zsh
# 显式安装到当前用户目录，不覆盖已有工具，也不注册后台服务。
set -eu
cd "${0:A:h}"
lib="$HOME/.local/lib/with-test-service"
bin="$HOME/.local/bin/with-test-service"
for target in "$lib" "$bin"; do
    if [[ -e "$target" || -L "$target" ]]; then
        print -u2 "目标已存在，未覆盖 $target"
        exit 1
    fi
done
umask 077
/bin/mkdir -p "${bin:h}" "${lib:h}"
/bin/mkdir "$lib"
/usr/bin/install -m 600 control.py groups.py supervise.py "$lib/"
/usr/bin/install -m 700 with-test-service "$lib/"
/bin/ln -s ../lib/with-test-service/with-test-service "$bin"
print "已安装 $bin"
