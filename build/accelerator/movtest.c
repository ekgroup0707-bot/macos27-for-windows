#include "mov.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
static void is(const char *c,size_t n,int w,unsigned b,unsigned r){uint8_t m[20]={0};memcpy(m,c,n);m[n]=0xc3;Mov v;
 assert(mov_decode(m,n+2,&v)&&v.write==w&&v.bytes==b&&v.reg==r&&v.len==n);
 assert(mov_decode(m,n,&v));for(size_t s=0;s<n;s++)assert(!mov_decode(m,s,&v));}
#define IS(c,...) is(c,sizeof(c)-1,__VA_ARGS__)
#define NO(c) do{Mov v;assert(!mov_decode((const uint8_t*)c,sizeof(c)-1,&v));}while(0)
int main(){
IS("\x8a\x06",0,1,0);IS("\x40\x8a\x3e",0,1,7);IS("\x44\x88\x07",1,1,8);IS("\x66\x8b\x0e",0,2,1);IS("\x66\x44\x89\x3f",1,2,15);
IS("\x8b\x06",0,4,0);IS("\x41\x89\x10",1,4,2);IS("\x48\x8b\x1e",0,8,3);IS("\x4c\x89\x27",1,8,12);
IS("\x8b\x46\x10",0,4,0);IS("\x8b\x86\0\1\0\0",0,4,0);IS("\x8b\x05\0\1\0\0",0,4,0);IS("\x8b\x04\x24",0,4,0);IS("\x8b\x44\x24\x10",0,4,0);
IS("\x8b\x84\x8e\0\1\0\0",0,4,0);IS("\x8b\x04\x25\0\1\0\0",0,4,0);IS("\x41\x8b\x45\0",0,4,0);IS("\x41\x8b\x04\x24",0,4,0);
NO("\x8b\xc6");NO("\x8a\x26");NO("\xc7\x07\1\0\0\0");NO("\x0f\xb6\x06");NO("\x0f\x38\xf0\x06");NO("\xf0\x87\x07");NO("\xf3\xa5");NO("\xc5\xf9\x6f\x06");NO("");
Mov m;uint64_t b=0x1122334455667788,v=0xffffeeeeddddccbb;
mov_decode((void*)"\x8a\x06",2,&m);assert(mov_read(&m,b,v)==0x11223344556677bb);
mov_decode((void*)"\x66\x8b\x06",3,&m);assert(mov_read(&m,b,v)==0x112233445566ccbb);
mov_decode((void*)"\x8b\x06",2,&m);assert(mov_read(&m,b,v)==0xddddccbb);
mov_decode((void*)"\x48\x8b\x06",3,&m);assert(mov_read(&m,b,v)==v);
mov_decode((void*)"\x66\x89\x06",3,&m);assert(mov_part(&m,b)==0x7788);
puts("mov: ok");}
