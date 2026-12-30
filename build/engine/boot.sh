# boot.sh DIR-of-bin NAME ACCEL...: Ambrosia with an empty disk
B=$1; N=$2; shift 2
rm -rf r-$N; mkdir r-$N; cd r-$N; truncate -s 64M disk.img; truncate -s 34M aux.img
cp ../a/ambrosia-0.1.7/ambrosia.bin .
(sleep 30; ) &
WE="DISPLAY=:7 REIMS_VGPU_LOG=info" timeout 45 /work/work/w.sh $B/qemu-system-aarch64.exe "$@" -machine vmapple,uuid=0x1234 -m 4096M -smp 4 -bios ambrosia.bin -nodefaults \
 -drive file=aux.img,if=pflash,format=raw -drive file=disk.img,if=pflash,format=raw -drive file=aux.img,if=none,id=aux,format=raw -drive file=disk.img,if=none,id=root,format=raw,discard=unmap \
 -device vmapple-virtio-blk-pci,variant=aux,drive=aux -device vmapple-virtio-blk-pci,variant=root,drive=root \
 -netdev user,id=net0 -device virtio-net-pci,netdev=net0,romfile= -device reims-graphics-pci,id=gfx,resolution=1280x720 \
 -audiodev dsound,id=snd0 -device virtio-sound-pci,audiodev=snd0,streams=1 -trace qemu_system_shutdown_request -display none -serial file:serial.txt -monitor none > out.txt 2>&1
echo "$N rc $?"
