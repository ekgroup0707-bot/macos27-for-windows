. /work/reims-env.sh; cd /work/reims-w
cargo rustc --profile release -p reims-vgpu-c --lib --crate-type staticlib --target x86_64-pc-windows-gnullvm -- --print native-static-libs
cargo build --profile release -p reims-vgpu-c -p reims-vgpu --bin reims-vgpu-compile --target x86_64-pc-windows-gnullvm
