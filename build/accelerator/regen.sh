Q=/work/src-qemu/repo/accel/rootstock
cd /work/work && python3 -I gen.py $Q/rootstock-all.c win.tmpl $Q/rootstock-windows.c && cp mov.h probe.h $Q/
