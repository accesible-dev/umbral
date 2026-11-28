#!/bin/bash
# Herramienta de depuración para desarrolladores: arranca en un Mac la misma
# máquina que crea Umbral, pero con un disco temporal y la ventana gráfica
# de QEMU visible, para ver qué hace Windows Setup.
#
# Uso: bash depurar-en-mac.sh [nombre de la máquina]   (por defecto "Windows 11")
# No modifica la máquina de Umbral: usa un disco y unas variables UEFI nuevos
# en /tmp/umbral-depurar.
set -u
NAME="${1:-Windows 11}"
APP=/Applications/Umbral.app
Q="$APP/Contents/MacOS"
D="$APP/Contents/Resources/qemu"
SUP="$HOME/Library/Application Support/Umbral"
VM="$SUP/Machines/$NAME.umbralvm"
T=/tmp/umbral-depurar
mkdir -p "$T"

ISO="$(ls "$SUP"/Cache/Windows/*.iso | head -1)"
VIRTIO="$SUP/Cache/virtio-win.iso"
UN="$VM/install/umbral-unattend.iso"
echo "ISO: $ISO"
echo "Desatendida: $UN"
ls -l "$ISO" "$VIRTIO" "$UN" || exit 1

rm -f "$T/disk.qcow2" "$T/vars.fd" "$T/qmp.sock"
"$Q/qemu-img" create -f qcow2 "$T/disk.qcow2" 64G >/dev/null
cp "$D/edk2-arm-vars.fd" "$T/vars.fd"
truncate -s "$(stat -f %z "$D/edk2-aarch64-code.fd")" "$T/vars.fd"

c() { printf '%s' "$1" | sed 's/,/,,/g'; }

"$Q/qemu-system-aarch64" \
  -name "Umbral depurar" -L "$D" \
  -machine virt,highmem=on -accel hvf -cpu host -smp 4 -m 8192M \
  -rtc base=localtime,clock=host -nodefaults -monitor none -serial none -parallel none \
  -drive "if=pflash,format=raw,unit=0,readonly=on,file=$(c "$D/edk2-aarch64-code.fd")" \
  -drive "if=pflash,format=raw,unit=1,file=$(c "$T/vars.fd")" \
  -device ramfb -display cocoa,show-cursor=on \
  -device qemu-xhci,id=xhci,p2=8,p3=8 \
  -device usb-kbd,bus=xhci.0 -device usb-tablet,bus=xhci.0 \
  -drive "if=none,id=disk0,format=qcow2,discard=unmap,detect-zeroes=unmap,cache=writeback,file=$(c "$T/disk.qcow2")" \
  -device nvme,drive=disk0,serial=UMBRALDBG,bootindex=0 \
  -drive "if=none,id=winiso,media=cdrom,readonly=on,file=$(c "$ISO")" \
  -device usb-storage,bus=xhci.0,drive=winiso,removable=on,bootindex=1 \
  -drive "if=none,id=unattend,media=cdrom,readonly=on,file=$(c "$UN")" \
  -device usb-storage,bus=xhci.0,drive=unattend,removable=on,bootindex=2 \
  -drive "if=none,id=virtio,media=cdrom,readonly=on,file=$(c "$VIRTIO")" \
  -device usb-storage,bus=xhci.0,drive=virtio,removable=on,bootindex=3 \
  -audiodev coreaudio,id=snd0 -device usb-audio,bus=xhci.0,audiodev=snd0 \
  -netdev user,id=net0 -device virtio-net-pci,netdev=net0,romfile= \
  -object rng-random,id=rng0,filename=/dev/urandom -device virtio-rng-pci,rng=rng0 \
  -qmp "unix:$T/qmp.sock,server=on,wait=off" \
  -boot menu=off,strict=off &
echo "QEMU en marcha (PID $!). Pulsa una tecla en su ventana si pide arrancar desde el CD."
wait
echo "QEMU terminó con estado $?"
