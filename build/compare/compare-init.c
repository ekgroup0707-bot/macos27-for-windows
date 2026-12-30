/* The first program of the comparison's Linux: how long short work and handing over between CPUs takes. */
#define _GNU_SOURCE
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec+t.tv_nsec/1e9;}
static uint32_t ror(uint32_t x,int n){return x>>n|x<<(32-n);}
static uint32_t mix(int n){volatile int v=n;int rounds=v;uint32_t a=0x6a09e667,b=0xbb67ae85,c=0x3c6ef372,d=0xa54ff53a,e=0x510e527f,f=0x9b05688c,g=0x1f83d9ab,h=0x5be0cd19;
 for(int i=0;i<rounds;i++){uint32_t t1=h+(ror(e,6)^ror(e,11)^ror(e,25))+((e&f)^(~e&g))+0x428a2f98u+i,t2=(ror(a,2)^ror(a,13)^ror(a,22))+((a&b)^(a&c)^(b&c));h=g;g=f;f=e;e=d+t1;d=c;c=b;b=a;a=t1+t2;}
 return a^b^c^d^e^f^g^h;}
static void pin(int cpu){cpu_set_t s;CPU_ZERO(&s);CPU_SET(cpu,&s);sched_setaffinity(0,sizeof s,&s);}
static void busy(double us){double e=now()+us/1e6;while(now()<e);}
static int to[2],fro[2];static double gap;static int rounds;
static void*other(void*p){char c;pin(1);for(int i=0;i<rounds;i++){if(read(to[0],&c,1)!=1)break;c++;busy(gap);if(write(fro[1],&c,1)!=1)break;}return 0;}
/* A round: this CPU wakes the other one, which works for @g us, wakes this one, and that works as long. The microseconds beside the work */
static double hand(double g,int n,int*good){pthread_t t;char c=0;gap=g;rounds=n;if(pipe(to)||pipe(fro))return -1;
 pin(0);pthread_create(&t,0,other,0);double at=now();
 for(int i=0;i<n;i++){char was=c;if(write(to[1],&c,1)!=1||read(fro[0],&c,1)!=1||c!=(char)(was+1))*good=0;busy(g);}
 double took=now()-at;pthread_join(t,0);for(int i=0;i<2;i++){close(to[i]);close(fro[i]);}
 return took/n*1e6-2*g;}
static void*w(void*p){*(uint32_t*)p=mix(8000000);return 0;}
int main(void){
 setvbuf(stdout,0,_IONBF,0);mount("dev","/dev","devtmpfs",0,0);mount("proc","/proc","proc",0,0);
 int good=1;long cpus=sysconf(_SC_NPROCESSORS_ONLN);mix(1000000);
 double t=now();uint32_t one=mix(8000000);double ti=now()-t;
 double h0=1e9,h20=1e9,h50=1e9,h150=1e9;
 if(cpus>1)for(int i=0;i<3;i++){double a;
  if((a=hand(0,3000,&good))<h0)h0=a; if((a=hand(20,1500,&good))<h20)h20=a;
  if((a=hand(50,1000,&good))<h50)h50=a; if((a=hand(150,500,&good))<h150)h150=a;}
 cpu_set_t all;CPU_ZERO(&all);for(int i=0;i<cpus;i++)CPU_SET(i,&all);sched_setaffinity(0,sizeof all,&all);
 t=now();for(int i=0;i<300;i++){pid_t p=fork();if(!p)_exit(7);int st;waitpid(p,&st,0);good&=WIFEXITED(st)&&WEXITSTATUS(st)==7;}double tp=(now()-t)/300*1e6;
 pthread_t th[64];uint32_t r[64];if(cpus>64)cpus=64;
 t=now();for(int i=0;i<cpus;i++)pthread_create(&th[i],0,w,&r[i]);for(int i=0;i<cpus;i++){pthread_join(th[i],0);good&=r[i]==one;}double ta=now()-t;
 printf("\ncompare: cpus %ld hand0 %.1f hand20 %.1f hand50 %.1f hand150 %.1f fork %.1f one %.4f all %.4f %s\n",cpus,h0,h20,h50,h150,tp,ti,ta,good?"right":"WRONG");
 sync();reboot(RB_POWER_OFF);for(;;)pause();}
