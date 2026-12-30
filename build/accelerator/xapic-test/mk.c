/* low.bin: the first memory of a machine, as run-vm's start.rs has it. mk flat cpus own heapMiB test entry ram_at ramMiB tsc_hz apic_hz low_base */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stddef.h>
#include "monitor_abi.h"
#define M (1<<20)
#define N(i) strtoull(v[i],0,0)
int main(int c,char**v){static uint8_t im[64*M];FILE*f=fopen(v[1],"rb");size_t n=fread(im,1,sizeof im,f);MonitorImageHeader*h=(void*)im;
 uint64_t heap=2*M+((h->memory+2*M-1)&~(2ull*M-1)),hl=N(4)*M,cache=heap+hl;static uint8_t low[0x10000];
 MonitorBoot*b=(void*)(low+0x8000);*b=(MonitorBoot){.magic=MONITOR_MAGIC,.version=MONITOR_VERSION,.cpus=N(2),.own_cpus=N(3),.image={2*M,h->memory},.heap={heap,hl},.cache={cache,64*M},.shared={0xc000,sizeof(MonitorShared)},
 .ram={N(7),N(8)*M},.low_base=N(11),.arm_entry=N(6),.arm_x0=N(5),.counter_hz=24000000,.tsc_hz=N(9),.apic_hz=N(10),.pa_bits=40,.spis=512,.gicd=0x8000000,.gicr=0x80a0000,.mwait_leaves=1};
 uint64_t*t=(void*)(low+0x1000);t[0]=0x2003;for(int i=0;i<4;i++)t[512+i]=(0x3000+i*4096)|3;for(uint64_t i=0;i<2048;i++)t[1024+i]=(i*2*M)|0x83;
 /* tables end at 0x7000 */
 f=fopen("low.bin","wb");fwrite(low,1,0xc000,f);fclose(f);
 fprintf(stderr,"own_cpus %x log at %zx end at %zx saved %zx\n",h->own_cpus,offsetof(MonitorShared,log)+0xc000,offsetof(MonitorShared,log_end)+0xc000,sizeof(((MonitorShared*)0)->log));}
