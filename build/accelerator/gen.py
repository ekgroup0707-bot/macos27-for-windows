import re,sys
src=open(sys.argv[1]).read().split('\n'); t=open(sys.argv[2]).read()
def comment_start(i):
    # preceding comment block directly above line i
    if i>0 and src[i-1].rstrip().endswith('*/'):
        j=i-1
        while not src[j].lstrip().startswith('/*'): j-=1
        if src[j].startswith('/*') and '-----' not in src[j]: return j
    return i
def func(name):
    for i,l in enumerate(src):
        if re.match(r'^(static |bool |void |unsigned |uint32_t )',l) and re.search(r'\b'+name+r'\(',l):
            j=i
            while ';' not in src[j] and src[j]!='{': j+=1
            if src[j]!='{': continue
            k=j
            while src[k]!='}': k+=1
            return '\n'.join(src[comment_start(i):k+1])
    raise SystemExit('no '+name)
def block(start,end):
    i=next(n for n,l in enumerate(src) if start(l)); k=i
    while not end(src[k]): k+=1
    return '\n'.join(src[comment_start(i):k+1])
def sub(m):
    n=m.group(1)
    if n=='TYPE OwnCPU': return block(lambda l:l=='typedef struct OwnCPU {',lambda l:l=='} OwnCPU;')
    if n=='TYPES': return block(lambda l:l.startswith('static const TypeInfo rootstock_types'),lambda l:l=='};')
    r=func(n)
    if n=='monitor_call':
        o='''        /* KVM takes this one where there is a file. */
'''
        assert o in r; r=r.replace(o,'''        if (rs->store) {
            qemu_sem_post(&rs->store_call);
        }
''')
    if n=='tell_holds': r=r.replace('/* For the end of the log. */\n','')
    return r
open(sys.argv[3],'w').write(re.sub(r'@@(.+?)@@',sub,t))
