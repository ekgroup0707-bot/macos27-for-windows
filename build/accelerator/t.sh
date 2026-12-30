cd /work/work/run
exec timeout ${T:-40} ../w.sh ./qemu-system-aarch64.exe -M virt -accel rootstock,monitor=rootstock.bin,${ST:-store=store.bin,store-size=256M} -smp 2 -m 256M -nodefaults -nic none -display none -serial file:uart.txt -kernel kernel.img "$@"
