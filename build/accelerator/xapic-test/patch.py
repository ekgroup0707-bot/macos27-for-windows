import sys,re,struct
b=bytearray(open(sys.argv[1],'rb').read())
# TCG has no clock of constant rate to offer, and the port device takes bytes alone.
n=0
for m in re.finditer(rb'\xba\x00\x5e(\x00\x00)?',bytes(b)):
    i=bytes(b[m.end():m.end()+24]).find(b'\xef')
    if i>=0: b[m.end()+i]=0xee; n+=1
k=[m.start() for m in re.finditer(struct.pack('<I',0x80000007),bytes(b))]
print(n,'ports',[(hex(x),b[x-24:x+16].hex()) for x in k])
for x in k:
    if b[x+4:x+8]==struct.pack('<I',8): b[x:x+8]=struct.pack('<II',1,4); print('need at',hex(x))
open(sys.argv[2],'wb').write(b)
