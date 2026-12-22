import sys; sys.path.insert(0,sys.argv[2])
from m0 import *
img=open(sys.argv[1],'rb').read()
class Nor:                                   # 8 MB SPI flash model
    def __init__(s): s.m=bytearray(b'\xff'*0x800000); s.log=[]; s.buf=b''; s.reset()
    def reset(s): s.buf=bytearray()
    def end(s):
        b=s.buf
        if len(b)>=4:
            a=int.from_bytes(b[1:4],'big')
            if b[0]==0x20: a&=~0xfff; s.m[a:a+4096]=b'\xff'*4096; s.log.append(('erase',a))
            elif b[0]==2:
                for i,x in enumerate(b[4:]): s.m[(a&~255)|((a+i)&255)]&=x
                s.log.append(('prog',a,len(b)-4))
            elif b[0]==3: s.log.append(('read',a))
        s.reset()
def build():
    c=CPU(img); nor=Nor(); lcd=[]
    def xfer(port):
        base=0xf8800+port*256
        def f(v,n):
            tx,rx,ln=c.rd(base,4),c.rd(base+4,4),c.rd(base+8,4); tl,rl=ln>>16,ln&0xffff
            out=bytes(c.rd(tx+i,1) for i in range(tl))
            if port==1: lcd.append((c.io.get(0xf870a,0)&1,out))
            else:
                if rl:
                    if out[0]==5: res=b'\0'*rl
                    elif out[0]==3: a=int.from_bytes(out[1:4],'big'); res=bytes(nor.m[a:a+rl]); nor.log.append(('read',a,rl))
                    else: res=b'\0'*rl
                    for i,x in enumerate(res): c.wr(rx+i,x,1)
                else: nor.buf+=out
        c.mmio_w[base+0xf]=f; c.mmio_r[base+0x10]=lambda n:1
    xfer(1); xfer(2)
    c.mmio_w[0xf871e]=lambda v,n: (nor.end() if v&1 else nor.reset())
    c.hooks[0x1014550]=lambda s:0            # debug printf
    for a in (0x1013534,0x1013538): c.hooks[a]=lambda s:0   # delays
    return c,nor,lcd
def send(c,cmd,pl=b''):
    body=bytes([cmd])+pl; n=len(body)+1; f=n.to_bytes(2,'little')+body; f=b'\x55'+f+bytes([sum(f)&255])
    for i,x in enumerate(f): c.wr(0x224fc+i,x,1)
    c.wr(0x2004c,len(f),4); c.wr(0x235b4,1,1); c.wr(0x235b5,0,1)
    for _ in range(3): c.call(0x10128fe)
    c.call(0x10129a8)
    return bytes(c.rd(0x23560+i,1) for i in range(4)).hex()
