#!/bin/sh
# 在车机上重新编译 carview（可选）。
# 仓库里的 deploy/carview 已是可直接运行的车机二进制（x86_64 Linux，MCU2）。
#
# 车机上通常没有完整编译环境；下面示例假定你已在车机上准备好
# gcc-13 + X11/jpeg 头文件的 sysroot（例如解包一份工具链到 /tmp/apviz-build/root），
# 并按需调整 R 与 -I 路径。
set -eu
R="${R:-/tmp/apviz-build/root}"
SRC="${1:-/tmp/carview.c}"

export PATH="$R/usr/bin:$PATH"
export LD_LIBRARY_PATH="$R/usr/lib/x86_64-linux-gnu:$R/lib/x86_64-linux-gnu"

gcc-13 --sysroot="$R" -I"$R/usr/include" \
  -B"$R/usr/lib/gcc/x86_64-linux-gnu/13" -B"$R/usr/lib/x86_64-linux-gnu" \
  -L"$R/usr/lib/gcc/x86_64-linux-gnu/13" -L"$R/usr/lib/x86_64-linux-gnu" \
  -O2 -Wl,--allow-shlib-undefined \
  -o /tmp/carview "$SRC" \
  /usr/lib/libX11.so.6 /usr/lib/libjpeg.so.8 -ldl

# 部署到车机持久目录（/home 为 noexec，运行时由 carview-run.sh 复制到 /run）
cp -f /tmp/carview /home/tesla/carview
chmod 755 /home/tesla/carview
echo "已部署：/home/tesla/carview"
