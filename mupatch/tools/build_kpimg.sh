#!/bin/bash
set -e
cd /root/.codebuddy/artifact/muhuan/kpatch_src/kernel

CROSS=/opt/android/wrappers/aarch64-linux-gnu-
CFLAGS="-Wall -fno-builtin -std=gnu11 -nostdinc -mgeneral-regs-only -ffixed-x18"
CFLAGS="$CFLAGS -DANDROID"
CFLAGS="$CFLAGS -fno-pic -fno-pie -fno-plt -mcmodel=small"
INC="-I. -Iinclude -Ipatch/include -Ilinux -Ilinux/include -Ilinux/arch/arm64/include -Ilinux/tools/arch/arm64/include"

compile() {
  src="$1"; opt="$2"; extra="$3"
  obj="${src%.c}.o"
  ${CROSS}gcc $CFLAGS $INC -include kpimg_vis.h -c $opt $extra -o "$obj" "$src"
}

# 全部 C 源（base + patch）
for f in base/*.c base/puff/*.c patch/*.c patch/common/*.c patch/module/*.c patch/ksyms/*.c patch/android/*.c; do
  case "$f" in
    *log.c) continue ;;
    base/puff/puff.c) compile "$f" -O2 "-DINFLATE_ALLOW_INVALID_DISTANCE_TOOFAR_ARRR" ;;
    base/sha256.c)    compile "$f" -O0 "" ;;
    base/map.c)       compile "$f" -Os "" ;;
    *)                compile "$f" -O2 "" ;;
  esac
done

# 汇编源
for f in base/*.S base/puff/*.S; do
  ${CROSS}gcc $CFLAGS $INC -c -o "${f%.S}.o" "$f"
done

echo "=== objects built ==="
ls -la base/map.o
