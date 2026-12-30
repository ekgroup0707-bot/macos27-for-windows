; The first program of a PC: every CPU to 64 bits, and into the monitor as abi promises.
bits 16
org 0xf0000
%define O(x) ((x)-0xf0000)
s16: cli
 mov ax,0xf000
 mov ds,ax
 lgdt [O(gdtr)]
 mov eax,cr0
 or al,1
 mov cr0,eax
 jmp dword 0x18:s32
bits 32
s32: mov ax,0x10
 mov ds,ax
 mov es,ax
 mov ss,ax
 mov ecx,0x1b
 rdmsr
 test ah,1
 jz ap
 ; the others, as many as there are
 mov dword [0xfee000f0],0x1ff
 mov dword [0xfee00300],0xc4500
 mov ecx,300000
.w: pause
 loop .w
 mov dword [0xfee00300],0xc46f0
ap: mov dword [0xfee000f0],0xff ; off again, as after a reset
 mov eax,1
 cpuid
 shr ebx,24
 mov esi,ebx
 mov eax,cr4
 or eax,0x620
 mov cr4,eax
 mov eax,0x1000
 mov cr3,eax
 mov ecx,0xc0000080
 rdmsr
 or eax,0x900
 wrmsr
 mov eax,0x80000031
 mov cr0,eax
 jmp 0x08:s64
bits 64
s64: mov edi,0x8000
 mov eax,0x200000
 jmp rax
align 8
gdt: dq 0,0x00af9b000000ffff,0x00cf93000000ffff,0x00cf9b000000ffff
gdtr: dw 31
 dd gdt
times 0xfff0-($-$$) db 0
bits 16
 jmp 0xf000:0
times 0x10000-($-$$) db 0
