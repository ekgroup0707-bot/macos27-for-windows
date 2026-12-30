. /work/dl/env.sh
export PKG_CONFIG_LIBDIR=$PKG_CONFIG_LIBDIR:/work/dist/lib/pkgconfig
cd /work/b-reims && ninja -j5 -k 20 qemu-system-aarch64.exe
