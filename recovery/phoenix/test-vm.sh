#!/bin/bash
set -eu
cd "$(dirname "$0")"
d=$(mktemp -d)
echo "$d"
mkdir -p "$d"/{proc,sys,dev,tmp,usr/bin,usr/lib,etc,root,opt/phoenix}
mkdir -p "$d/usr/lib/python3.14"; (cd /usr/lib/python3.14; tar --exclude=site-packages -cf - .) | tar -xf - -C "$d/usr/lib/python3.14"
cp /usr/bin/python3.14 "$d/usr/bin/"
ln -s python3.14 "$d/usr/bin/python3"
ln -s usr/lib "$d/lib"; ln -s usr/lib "$d/lib64"
cp -L /lib64/ld-linux-x86-64.so.2 "$d/usr/lib"
cp phoenix Main.qml engine.py bootstrap.sh RAYMAN-GUIDE.md "$d/opt/phoenix/"
cp vmtest.py "$d/"
mkdir -p "$d/bin"
for bin in bash cp rm mkdir mktemp chmod sha256sum grep find readlink dirname ldd; do
    p=$(command -v "$bin")
    cp -L "$p" "$d/usr/bin/$bin"
done
ln -sf /usr/bin/bash "$d/bin/bash"
ln -sf /usr/bin/bash "$d/bin/sh"
printf '#!/usr/bin/python3 -u\nimport vmtest\n' > "$d/init"; chmod +x "$d/init"
echo 'deck:x:0:0:deck:/home/deck:/bin/sh' > "$d/etc/passwd"
echo 'root:x:0:' > "$d/etc/group"
mods=(/usr/lib/qt6/qml/{QtQml,QtQml/Models,QtQml/WorkerScript,QtQuick,QtQuick/Window})
cp --parents /usr/lib/qt6/plugins/platforms/libqoffscreen.so /usr/share/fonts/TTF/DejaVuSans.ttf "$d"
for m in "${mods[@]}"; do cp --parents "$m"/{qmldir,*.so} "$d"; done
ldd /usr/bin/python3.14 "$d"/usr/bin/* phoenix /usr/lib/qt6/plugins/platforms/libqoffscreen.so "$d"/usr/lib/python3.14/lib-dynload/*.so $(find "$d/usr/lib/qt6/qml" -name '*.so') 2>/dev/null | awk '/=> \//{print $3}' | sort -u | xargs -I{} cp -L {} "$d/usr/lib/"
(cd "$d"; find . -print0 | cpio --null -o -H newc --owner=0:0) | zstd -1 -q > "$d.cpio.zst"
timeout 40 qemu-system-x86_64 -enable-kvm -cpu host -m 3072 -nodefaults -display none -serial file:"$d.log" -no-reboot -nic none -kernel /usr/lib/modules/7.3.11-1-omarchy/vmlinuz -initrd "$d.cpio.zst" -append 'console=ttyS0 quiet PYTHONHASHSEED=1 panic=1 rdinit=/init' </dev/null
cat "$d.log"
grep -q VM_PASS "$d.log"
