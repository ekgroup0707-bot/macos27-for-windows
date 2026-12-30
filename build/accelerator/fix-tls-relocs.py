"""Takes the 32-bit base relocations out of a 64-bit program: GNU ld makes them for offsets into .tls, which don't move.
reloc.py IN OUT [new base]: with a base, also moves the program there by hand, as Windows does at each start."""
import pefile,sys
src,out=sys.argv[1:3]; base=int(sys.argv[3],16) if len(sys.argv)>3 else None; keep='--as-is' in sys.argv
p=pefile.PE(src); tls=p.DIRECTORY_ENTRY_TLS.struct; size=tls.EndAddressOfRawData-tls.StartAddressOfRawData
high=[]; wide=[]; at=p.OPTIONAL_HEADER.DATA_DIRECTORY[5]; off=p.get_offset_from_rva(at.VirtualAddress); end=off+at.Size
d=bytearray(open(src,'rb').read()); i=off
while i<end:
    page=int.from_bytes(d[i:i+4],'little'); n=int.from_bytes(d[i+4:i+8],'little')
    if n<8: break
    for j in range(i+8,i+n,2):
        e=int.from_bytes(d[j:j+2],'little'); rva=page+(e&0xfff)
        if e>>12==3: high.append((j,rva,p.get_dword_at_rva(rva)))
        elif e>>12==10: wide.append(rva)
        elif e>>12: raise SystemExit('type %d'%(e>>12))
    i+=n
bad=[h for h in high if h[2]>=size]
print(out,'32-bit:',len(high),'64-bit:',len(wide),'tls size',hex(size),'not an offset into it:',len(bad),bad[:5])
if bad: raise SystemExit(1)
if not keep:
    for j,_,_ in high: d[j:j+2]=(int.from_bytes(d[j:j+2],'little')&0xfff).to_bytes(2,'little')
if base:
    by=base-p.OPTIONAL_HEADER.ImageBase
    for rva in wide: o=p.get_offset_from_rva(rva); d[o:o+8]=((int.from_bytes(d[o:o+8],'little')+by)%2**64).to_bytes(8,'little')
    if keep:
        for _,rva,v in high: o=p.get_offset_from_rva(rva); d[o:o+4]=((v+by)%2**32).to_bytes(4,'little')
    h=p.OPTIONAL_HEADER.get_file_offset(); d[h+24:h+32]=base.to_bytes(8,'little')
    f=h+70; d[f:f+2]=(int.from_bytes(d[f:f+2],'little')&~0x60).to_bytes(2,'little')
open(out,'wb').write(d)
