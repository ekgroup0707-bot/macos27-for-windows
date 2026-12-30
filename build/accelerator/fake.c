/* A stand-in for WinHvPlatform.dll: its first vCPU plays a script in the monitor's place. For tests under Wine alone. */
#include <windows.h>
#include <winhvplatform.h>
#undef far
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "monitor_abi.h"
#define LOW (1ULL<<38)
#define X __declspec(dllexport)
static struct{UINT64 at,size;char*host;int w;}map[512];static int nmap;static CRITICAL_SECTION cs;
static UINT64 reg[64][64],act[64];static volatile LONG cancel[64];static volatile LONG irqs,cpus_made;static int boots,step;static HANDLE irq;
BOOL WINAPI DllMain(HINSTANCE h,DWORD r,LPVOID p){if(r==DLL_PROCESS_ATTACH){InitializeCriticalSection(&cs);irq=CreateEvent(0,0,0,0);}return TRUE;}
#define SAY(...) (fprintf(stderr,"fake: " __VA_ARGS__),fflush(stderr))
#define CHECK(c) do{if(!(c)){SAY("FAILED line %d: %s\n",__LINE__,#c);ExitProcess(99);}}while(0)
static char*gpa(UINT64 at){char*r=0;EnterCriticalSection(&cs);for(int i=0;i<nmap;i++)if(map[i].size&&at>=map[i].at&&at-map[i].at<map[i].size)r=map[i].host+(at-map[i].at);LeaveCriticalSection(&cs);return r;}
X HRESULT WINAPI WHvGetCapability(WHV_CAPABILITY_CODE c,VOID*b,UINT32 n,UINT32*w){UINT64 v=c==0?1:c==0x1004?2100000000:c==0x1005?200000000:0;memcpy(b,&v,n<8?n:8);*w=8;return 0;}
X HRESULT WINAPI WHvCreatePartition(WHV_PARTITION_HANDLE*p){*p=(void*)1;return 0;}
static UINT32 mode;static UINT64 probing;
X HRESULT WINAPI WHvDeletePartition(WHV_PARTITION_HANDLE p){for(int i=0;i<64;i++)CHECK(!act[i]);memset(map,0,sizeof map);nmap=0;SAY("partition deleted\n");return 0;}
X HRESULT WINAPI WHvSetupPartition(WHV_PARTITION_HANDLE p){return 0;}
X HRESULT WINAPI WHvSetPartitionProperty(WHV_PARTITION_HANDLE p,WHV_PARTITION_PROPERTY_CODE c,const VOID*b,UINT32 n){SAY("property %x, %u bytes, %x\n",c,n,*(UINT32*)b);if(c==0x1005){mode=*(UINT32*)b;const char*f=getenv("FAKE_APIC");if(f&&!strcmp(f,"refuse")&&mode==2)return 0x80070057;}return 0;}
X HRESULT WINAPI WHvMapGpaRange(WHV_PARTITION_HANDLE p,VOID*s,WHV_GUEST_PHYSICAL_ADDRESS a,UINT64 n,WHV_MAP_GPA_RANGE_FLAGS f){
 CHECK(!((UINT64)s&4095)&&!(a&4095)&&!(n&4095)&&n);MEMORY_BASIC_INFORMATION m;CHECK(VirtualQuery(s,&m,sizeof m)&&m.State==MEM_COMMIT);
 EnterCriticalSection(&cs);int i;for(i=0;i<nmap;i++)CHECK(!map[i].size||a>=map[i].at+map[i].size||a+n<=map[i].at);
 for(i=0;i<nmap&&map[i].size;i++);if(i==nmap)nmap++;map[i].at=a;map[i].size=n;map[i].host=s;map[i].w=f&2;LeaveCriticalSection(&cs);return 0;}
X HRESULT WINAPI WHvUnmapGpaRange(WHV_PARTITION_HANDLE p,WHV_GUEST_PHYSICAL_ADDRESS a,UINT64 n){EnterCriticalSection(&cs);int f=0;for(int i=0;i<nmap;i++)if(map[i].size==n&&map[i].at==a){map[i].size=0;f=1;}LeaveCriticalSection(&cs);CHECK(f);return 0;}
X HRESULT WINAPI WHvAdviseGpaRange(WHV_PARTITION_HANDLE p,const WHV_MEMORY_RANGE_ENTRY*r,UINT32 n,WHV_ADVISE_GPA_RANGE_CODE c,const VOID*b,UINT32 z){CHECK(z==8&&n==1&&gpa(r->GuestAddress));return 0;}
X HRESULT WINAPI WHvTranslateGva(WHV_PARTITION_HANDLE p,UINT32 v,WHV_GUEST_VIRTUAL_ADDRESS g,WHV_TRANSLATE_GVA_FLAGS f,WHV_TRANSLATE_GVA_RESULT*r,WHV_GUEST_PHYSICAL_ADDRESS*o){r->ResultCode=0;*o=g;return 0;}
X HRESULT WINAPI WHvCreateVirtualProcessor(WHV_PARTITION_HANDLE p,UINT32 v,UINT32 f){CHECK(!act[v]);act[v]=1;memset(reg[v],0,sizeof reg[v]);SAY("vCPU %u made\n",v);return 0;}
X HRESULT WINAPI WHvDeleteVirtualProcessor(WHV_PARTITION_HANDLE p,UINT32 v){CHECK(act[v]);act[v]=0;return 0;}
X HRESULT WINAPI WHvCancelRunVirtualProcessor(WHV_PARTITION_HANDLE p,UINT32 v,UINT32 f){InterlockedExchange(&cancel[v],1);return 0;}
static UINT64*R(UINT32 v,UINT32 n){static UINT64 junk;return n<64?&reg[v][n]:&junk;}
X HRESULT WINAPI WHvGetVirtualProcessorRegisters(WHV_PARTITION_HANDLE p,UINT32 v,const WHV_REGISTER_NAME*n,UINT32 c,WHV_REGISTER_VALUE*o){for(UINT32 i=0;i<c;i++){o[i].Reg64=*R(v,n[i]);}return 0;}
X HRESULT WINAPI WHvSetVirtualProcessorRegisters(WHV_PARTITION_HANDLE p,UINT32 v,const WHV_REGISTER_NAME*n,UINT32 c,const WHV_REGISTER_VALUE*o){for(UINT32 i=0;i<c;i++)*R(v,n[i])=o[i].Reg64;return 0;}
X HRESULT WINAPI WHvRequestInterrupt(WHV_PARTITION_HANDLE p,const WHV_INTERRUPT_CONTROL*w,UINT32 n){CHECK(n==16&&w->Vector==MONITOR_VECTOR);InterlockedIncrement(&irqs);SetEvent(irq);return 0;}
static HRESULT port(WHV_RUN_VP_EXIT_CONTEXT*e,UINT32 v,UINT32 call){e->ExitReason=2;e->VpContext.Rip=reg[v][16];e->VpContext.InstructionLength=1;e->IoPortAccess.AccessInfo.IsWrite=1;e->IoPortAccess.AccessInfo.AccessSize=4;e->IoPortAccess.PortNumber=MONITOR_PORT;e->IoPortAccess.Rax=call;return 0;}
static HRESULT mem(WHV_RUN_VP_EXIT_CONTEXT*e,UINT32 v,UINT64 at,int w,const char*c,int n){e->ExitReason=1;e->VpContext.Rip=reg[v][16];e->MemoryAccess.Gpa=at;e->MemoryAccess.AccessInfo.AccessType=w;e->MemoryAccess.InstructionByteCount=n;memcpy(e->MemoryAccess.InstructionBytes,c,n);return 0;}
static HRESULT port(WHV_RUN_VP_EXIT_CONTEXT*e,UINT32 v,UINT32 call);
X HRESULT WINAPI WHvRunVirtualProcessor(WHV_PARTITION_HANDLE p,UINT32 v,VOID*b,UINT32 n){
 static UINT64 rip;WHV_RUN_VP_EXIT_CONTEXT*e=b;CHECK(n>=sizeof *e);memset(e,0,n);
 if(InterlockedExchange(&cancel[v],0)){e->ExitReason=0x2001;return 0;}
 if(gpa(0x1000)&&!gpa(0x100000)){ /* the probe: as a PC with this kind of CPU would answer */
  const char*f=getenv("FAKE_APIC");if(!f)f="x2";int x2=mode==2;UINT32*says=(void*)gpa(0x2000),*l=(void*)gpa(0x1800),*o=(void*)gpa(0x2100);
  CHECK(reg[0][16]==0x1000&&reg[0][28]==0x11&&!probing);
  if(!strcmp(f,"hang")){Sleep(1);e->ExitReason=0;return 0;}
  for(;*l!=~0u;l++,o+=4){int r[4];__asm__("cpuid":"=a"(r[0]),"=b"(r[1]),"=c"(r[2]),"=d"(r[3]):"a"(*l),"c"(0));memcpy(o,r,16);if(*l==1)o[2]=(o[2]&~(1u<<21))|(x2&&!strcmp(f,"x2"))<<21;}
  if(x2&&strcmp(f,"x2")){says[0]=1;says[1]=0xfee00900;e->ExitReason=4;return 0;}
  if(!strcmp(f,"none")){says[0]=2;e->ExitReason=1;return 0;}
  says[0]=4;says[1]=0xfee00900;says[2]=x2?0xfee00d00:0xfee00900;says[3]=0x50014;says[4]=2;return port(e,0,0);}
 MonitorBoot*boot=(void*)gpa(0x8000);MonitorShared*s=(void*)gpa(0xc000);
 if(v){ if(reg[v][16]==0x100000){CHECK(reg[v][6]==v&&reg[v][7]==0x8000);reg[v][16]++;}
  if(s->park){static MonitorRegisters*r;r=(void*)gpa(s->registers_at+v*s->registers_size);if(r&&r->parked!=s->park){r->parked=s->park;reg[v][16]=0x2000;return port(e,v,MONITOR_CALL_PARKED);}}
  Sleep(1);e->ExitReason=0;return 0;}
 MonitorItem*it=(void*)gpa(0x5000000);
 switch(step++){
 case 0:CHECK(reg[0][16]==0x100000&&reg[0][7]==0x8000&&reg[0][6]==0);CHECK(boot->magic==MONITOR_MAGIC&&boot->apic_hz==200000000&&boot->tsc_hz==2100000000&&boot->low_base==LOW);
  SAY("boot %d: cpus %u own %u heap %llx cache %llx+%llx ram %llx+%llx gicd %llx gicr %llx store %llx entry %llx x0 %llx\n",++boots,boot->cpus,boot->own_cpus,boot->heap.len,boot->cache.at,boot->cache.len,boot->ram.at,boot->ram.len,boot->gicd,boot->gicr,boot->store_len,boot->arm_entry,boot->arm_x0);
  CHECK(gpa(LOW+boot->ram.at));CHECK(!memcmp(gpa(0x100008),&boot->magic,8));CHECK(boots>1||!gpa(0x5000000));rip=reg[0][16];return mem(e,0,0x5000000,1,"\xc5\xfd\x7f\x07",4);
 case 1:CHECK(reg[0][16]==rip&&gpa(0x5000000));reg[0][8]=0xabcd00+'H';return mem(e,0,LOW+0x9000000,1,"\x44\x88\x07",3);
 case 2:CHECK(reg[0][16]==rip+3);reg[0][16]=0x5001ffe;memcpy(gpa(0x5001ffe),"\x41\x88\x07",3);reg[0][0]='i';return mem(e,0,LOW+0x9000000,1,"",0);
 case 3:CHECK(reg[0][16]==0x5002001);reg[0][0]='\n';return mem(e,0,LOW+0x9000000,1,"\x88\x07",2);
 case 4:reg[0][3]=~0ULL;return mem(e,0,LOW+0x9000018,0,"\x8b\x5f\x18",3);
 case 5:SAY("UART flags %llx\n",reg[0][3]);CHECK(reg[0][3]&&reg[0][3]<0x1000);reg[0][3]=~0ULL;return mem(e,0,LOW+0x9000018,0,"\x66\x8b\x5f\x18",4);
 case 6:CHECK(reg[0][3]>>16==0xffffffffffff);{const char*t="hello from the script\n";memcpy(s->log,t,strlen(t));s->log_end=strlen(t);}return port(e,0,MONITOR_CALL_LOG);
 case 7:s->registers_size=(sizeof(MonitorRegisters)+63)&~63;s->registers_at=0x5010000;
  if(!boot->store_len){step=12;e->ExitReason=0;return 0;}
  memset(gpa(0x5100000),0x5a+boots,4096);it[0]=(MonitorItem){MONITOR_DO_WRITE,0,0x5100000,8192,4096};it[1]=(MonitorItem){MONITOR_DO_READ_AHEAD,0,0,0,1<<20};it[2]=(MonitorItem){MONITOR_DO_GIVE_BACK,0,0,65536,65536};
  s->save_at=0x5000000;s->save_len=3;s->given=s->saved+1;return port(e,0,MONITOR_CALL_SAVE);
 case 8:if(s->saved!=s->given){step--;Sleep(1);e->ExitReason=0;return 0;}
  SAY("list done: %u %u %u\n",it[0].done,it[1].done,it[2].done);CHECK(it[0].done==1&&it[1].done==1);
  s->reads_at=0x5000000;it[5]=(MonitorItem){MONITOR_DO_READ,0,0x7000000,8192,4096};return port(e,0,MONITOR_CALL_READ|5<<8|1<<16);
 case 9:if(it[5].done==3){step--;it[5].done=0;Sleep(1);return port(e,0,MONITOR_CALL_READ|5<<8|1<<16);}
  CHECK(it[5].done==1);for(int i=0;i<4096;i++)CHECK(gpa(0x7000000)[i]==0x5a+boots);SAY("read back\n");e->ExitReason=0;return 0;
 case 12: /* interrupt: read the UART's line by enabling its interrupt */
  irqs=0;reg[0][0]=0x7ff;return mem(e,0,LOW+0x9000038,1,"\x89\x47\x38",3);
 case 13:reg[0][0]='!';return mem(e,0,LOW+0x9000000,1,"\x88\x07",2);
 case 14:SAY("interrupts %ld, level %llx raised %llx\n",irqs,s->level[0],s->raised[0]);CHECK(irqs>0&&(s->level[0]&2));e->ExitReason=0;return 0;
 case 15:{ /* stay for a while, parking whenever asked */
  static int n;MonitorRegisters*r=(void*)gpa(s->registers_at);r->on=1;r->pc=0x40001234;
  if(s->park&&r->parked!=s->park){r->parked=s->park;step--;SAY("parks\n");return port(e,0,MONITOR_CALL_PARKED);}
  if(n++<(boots==1?1500:1)){step--;Sleep(1);e->ExitReason=0;return 0;}
  n=0;if(boots<3){step=0;return port(e,0,MONITOR_CALL_RESET);}return port(e,0,MONITOR_CALL_OFF);}
 default:e->ExitReason=0;return 0;}
}
