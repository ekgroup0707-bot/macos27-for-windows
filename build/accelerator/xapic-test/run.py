import subprocess,sys,os,struct,time,json,socket,tempfile,shutil
# run.py flat test cpus own cpuflags [seconds] [heap]
flat,test,cpus,own,flags=sys.argv[1:6]; secs=float(sys.argv[6]) if len(sys.argv)>6 else 60; heap=sys.argv[7] if len(sys.argv)>7 else '64'
flat=os.path.abspath(flat); H=os.path.dirname(os.path.abspath(__file__)); d=tempfile.mkdtemp(dir='/tmp'); os.chdir(d)
hz=os.environ.get('TSC') or str(int(float(next(l for l in open('/proc/cpuinfo') if 'MHz' in l).split(':')[1])*1e6))
info=subprocess.run([H+'/mk',flat,cpus,own,heap,test,hex(2**64-1),'0x40000000','512' if test in('10','16') else '256',hz,'1000000000','0x100000000'],stderr=subprocess.PIPE,text=True,check=True).stderr.split()
n=int(cpus)+int(own); log,end,size=[int(info[i],16) for i in (4,7,9)]
p=subprocess.Popen([os.environ.get('QEMU','qemu-system-x86_64'),'-M','pc','-accel','tcg,thread=multi','-cpu',flags,'-smp',str(n),'-m','6G','-nodefaults','-display','none','-L','/usr/share/seabios','-bios',H+'/rom.bin',
 '-device','loader,file=low.bin,addr=0,force-raw=on','-device','loader,file=%s,addr=0x200000,force-raw=on'%flat,
 '-device','loader,addr=0x109000018,data=0x90,data-len=4', '-gdb','unix:g,server=on,wait=off',
 '-chardev','file,id=c,path=calls','-device','isa-debugcon,iobase=0x5e00,chardev=c','-qmp','unix:q,server=on,wait=off','-no-reboot'])
t0=time.time(); calls=b''; raised=False
def raise_line(n):
    """What a VMM does for a line: its level, its edge, and the vector to the vCPU that takes them, here as an MSI to the xAPIC."""
    global raised
    s=socket.socket(socket.AF_UNIX); s.connect('g'); s.settimeout(3)
    def c(t):
        s.sendall(b'+$%s#%02x'%(t.encode(),sum(t.encode())&255)); b=b''
        while not(b.count(b'#') and len(b)-b.index(b'#')>=3): b+=s.recv(65536)
        return b[b.index(b'$')+1:b.index(b'#')].decode()
    c('qSupported:'); assert c('Qqemu.PhyMemMode:1')=='OK'
    rd=lambda a,k:bytes.fromhex(c('m%x,%x'%(a,k))); wr=lambda a,v:c('M%x,%x:%s'%(a,len(v),v.hex()))
    e=struct.unpack('<Q',rd(end,8))[0]
    if b'raise line %d'%n in rd(log+max(0,e-600),min(e,600)):
        w,bit=n//64*8,struct.pack('<Q',1<<n%64)
        for at in (0xc000,0xc080): assert wr(at+w,bit)=='OK'
        cpu=struct.unpack('<I',rd(0xc100,4))[0]; assert wr(0xfee00000|cpu<<12,struct.pack('<I',0xe0))=='OK',cpu; raised=True
    s.sendall(b'+$D#44'); time.sleep(.05); s.close()
while time.time()-t0<secs and p.poll() is None:
    time.sleep(.2); calls=open('calls','rb').read() if os.path.exists('calls') else b''
    if set(calls)&{1,2,3,8,9}: break
    if test=='1' and not raised and len(calls)>3: raise_line(70)
time.sleep(.3)
s=socket.socket(socket.AF_UNIX); s.connect('q'); f=s.makefile('rw')
def q(c,**a):
    f.write(json.dumps({'execute':c,'arguments':a})+'\n'); f.flush()
    while True:
        r=json.loads(f.readline())
        if 'return' in r or 'error' in r: return r
f.readline(); q('qmp_capabilities')
q('pmemsave',val=log&~0xfff,size=0x5000,filename=d+'/shared')
regs=q('human-monitor-command',**{'command-line':'info registers -a'}).get('return','')
apic=q('human-monitor-command',**{'command-line':'info lapic'}).get('return','')

q('quit'); p.wait()
m=open('shared','rb').read(); b=log&~0xfff; e=struct.unpack_from('<Q',m,end-b)[0]; l=m[log-b:log-b+size]
text=(l[:e] if e<=size else l[e%size:]+l[:e%size]).decode('utf8','replace')
last=[c for c in calls if c in(1,2,3,8,9)]
end_={1:'OFF',2:'RESET',3:'CRASH'}.get(last[0] if last else 0,'LATE')

print('== test %s cpus %s own %s %s: %s in %.1f s, calls %d'%(test,cpus,own,flags,end_,time.time()-t0,len(calls)))
i=text.find('monitor: crash'); print(text[i:i+900] if i>=0 else text[-int(os.environ.get('LOG','1500')):])
if end_=='LATE': print('\n'.join(x for x in regs.split('\n') if 'RIP' in x or 'CPU#' in x or 'CR3' in x)); print(apic[:900])
shutil.rmtree(d)
