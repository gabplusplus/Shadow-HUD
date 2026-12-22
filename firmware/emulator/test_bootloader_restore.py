import sys; sys.path.insert(0,sys.argv[2])
from m0 import *
img=open(sys.argv[1],'rb').read()
FLAG=0x01000120
def boot(flash,flag,frames=(),label=''):
    c=CPU(img[:0x10000]); ev=[]
    fl=dict(flag=bytearray(flag)); store=flash
    c.hooks[0x1000a66]=lambda s:0                       # factory self-check (reports only)
    def rd(s):                                          # flash read(addr,buf,len)
        a,b,n=s.r[0],s.r[1],s.r[2]
        src=fl['flag'] if a==FLAG else store[a-0x01000200:a-0x01000200+n]
        for i in range(n): s.wr(b+i,src[i],1)
        return 0
    def er(s): ev.append(('erase-range',hex(s.r[0]),hex(s.r[1]))); store[0x10000:]=b'\xff'*(len(store)-0x10000); return 0
    def erp(s): ev.append(('clear update flag',hex(s.r[0]))); fl['flag'][:]=b'\xff'*32; return 0
    def wr(s):
        a,b,n=s.r[0]-0x01000200,s.r[1],s.r[2]
        assert a>=0x10000, "write into bootloader!"
        store[a:a+n]=bytes(s.rd(b+i,1) for i in range(n)); return 0
    c.hooks.update({0x10023a0:rd,0x1002268:er,0x100234c:erp,0x1002420:wr})
    for a in (0x1000414,0x1001d9a,0x1000c28,0x1001f54,0x1001974): c.hooks[a]=lambda s:0
    c.hooks[0x1001a40]=lambda s:0
    def app(s): ev.append('START APP'); raise Halt('app')
    def rst(s): ev.append('RESET'); raise Halt('reset')
    c.hooks[0x10002f8]=app; c.hooks[0x100047a]=rst
    q=list(frames); st={'n':0}; reps=[]
    def loop(s):
        st['n']+=1
        if st['n']%6==1:
            r=bytes(s.rd(0x2016c+i,1) for i in range(8))
            if r[0]==0x44: reps.append(r[:4].hex())
            if q:
                cmd,pl=q.pop(0); body=bytes([cmd])+pl; f=(len(body)+1).to_bytes(2,'little')+body; f=b'\x55'+f+bytes([sum(f)&255])
                for i,x in enumerate(f): s.wr(0x20108+i,x,1)
                s.wr(0x20020,len(f),4); s.wr(0x201c0,1,1); s.wr(0x201c1,0,1)
            elif st['n']>6*len(frames)+60: raise Halt('idle in update mode')
        s.wr(0x20002,1,1)
    c.hooks[0x100098a]=loop
    try: c.call(0x100090e)
    except Halt as e: end=str(e)
    print(f"{label}\n   events={ev} end={end} last replies={reps[-2:]}"); return fl['flag'],store
app=img[0x10000:]; pad=app+b'\xff'*(-len(app)%64)
def frames(data,good=True):
    n=len(data)//64; s=sum(data)+(0 if good else 1)
    return [(0x3d,n.to_bytes(2,'little'))]+[(0x3c,data[i*64:i*64+64]) for i in range(n)]+[(0x3b,(s&0xffffffff).to_bytes(4,'little'))]
new=lambda: bytearray(img+b'\xff'*0x4000)
UPD=b'\xaa\x55\xaa\x55'+b'\xff'*28
boot(new(),b'\xff'*32,label='1. normal power-on, no update flag')
f,s=boot(new(),UPD,label='2. update flag set, no data ever arrives (cable pulled / Mac crash)'); print('   flag still set, so next power-on returns to update mode:',f[0]==0xaa)
f,s=boot(new(),UPD,frames(pad,False),'3. full upload, wrong checksum'); print('   flag still set:',f[0]==0xaa)
f,s=boot(new(),UPD,frames(pad),'4. full upload of vendor image, right checksum'); print('   image in flash identical to vendor file:',bytes(s[:len(img)])==img,'| flag cleared:',f[0]==0xff)
mod=bytearray(pad); mod[-1000]^=1
f,s=boot(new(),UPD,frames(bytes(mod)),'5. MODIFIED image with matching checksum (is there a signature?)'); print('   accepted:',f[0]==0xff and bytes(s[0x10000:0x10000+len(mod)])==bytes(mod))
