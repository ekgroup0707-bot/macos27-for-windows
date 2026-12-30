; What a machine of the platform's really has: run by a vCPU of its own, in 32 bits, with no table of vectors, so that any fault ends it.
; At 0x2000: how far it came, APIC_BASE before and after, the APIC's version, a word with the bit of an interrupt it sent to itself.
; At 0x2100 on: four words of CPUID for each leaf listed at 0x1800, up to one of ~0.
bits 32
org 0x1000
%define R 0x2000
 mov esi,0x1800
 mov edi,0x2100
l: lodsd
 cmp eax,-1
 je d
 xor ecx,ecx
 cpuid
 stosd
 mov eax,ebx
 stosd
 mov eax,ecx
 stosd
 mov eax,edx
 stosd
 jmp l
d: mov dword [R],1
 mov ecx,0x1b
 rdmsr
 mov [R+4],eax
%ifdef X2
 or eax,0xc00
%else
 or eax,0x800
%endif
 wrmsr
 rdmsr
 mov [R+8],eax
 mov dword [R],2
 xor edx,edx
%ifdef X2
 mov ecx,0x803
 rdmsr
 mov [R+12],eax
 mov dword [R],3
 xor edx,edx
 mov ecx,0x80f
 mov eax,0x1ff
 wrmsr
 mov ecx,0x830
 mov eax,0x440e1
 wrmsr
 mov ecx,0x827
 rdmsr
%else
 mov edi,0xfee00000
 mov eax,[edi+0x30]
 mov [R+12],eax
 mov dword [R],3
 mov eax,0x1ff
 mov [edi+0xf0],eax
 mov [edi+0x310],edx
 mov eax,0x440e1
 mov [edi+0x300],eax
 mov eax,[edi+0x270]
%endif
 mov [R+16],eax
 mov dword [R],4
 mov dx,0x5e00
 out dx,eax
h: jmp h
