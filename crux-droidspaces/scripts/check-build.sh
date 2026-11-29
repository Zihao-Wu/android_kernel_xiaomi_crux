#!/bin/sh
cd /src/out-cruxp4 || exit 1
ls -la arch/arm64/boot/Image vmlinux
echo "--- kaslr/relocate 符号 ---"
grep -E "kaslr_early_init|__relocate_kernel" System.map
echo "count=$(grep -cE 'kaslr_early_init|__relocate_kernel' System.map)"
echo "--- stext / _text ---"
grep -E " T _text$| T stext$" System.map
echo "--- ELF 头 ---"
readelf -h vmlinux | head -14
echo "--- 动态段 ---"
readelf -d vmlinux 2>/dev/null | head -6
echo "--- 编译对象数 ---"
grep -c "CC " /work/logs/cruxp-build.log
echo "--- Image md5 ---"
md5sum arch/arm64/boot/Image
