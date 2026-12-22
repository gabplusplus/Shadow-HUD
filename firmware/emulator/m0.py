"""Tiny ARMv6-M (Cortex-M0) interpreter, for running the vendor screen firmware offline. No hardware access."""
import struct
M=0xffffffff
class Halt(Exception): pass
class CPU:
    def __init__(s,image,base=0x01000200,ram=(0x20000,0x10000)):
        # The image sits 0x200 into the chip's flash (0x01000000-0x0105ffff); the rest is erased (0xff).
        s.base=0x01000000; s.img=bytearray(b'\xff'*0x60000); s.img[base-s.base:base-s.base+len(image)]=image; s.rb,s.rl=ram; s.ram=bytearray(s.rl)
        s.r=[0]*16; s.n=s.z=s.c=s.v=0; s.hooks={}; s.mmio_r={}; s.mmio_w={}; s.io={}; s.count=0
    def rd(s,a,n):
        a&=M
        if s.rb<=a<s.rb+s.rl: return int.from_bytes(s.ram[a-s.rb:a-s.rb+n],'little')
        if s.base<=a<s.base+len(s.img): return int.from_bytes(s.img[a-s.base:a-s.base+n],'little')
        f=s.mmio_r.get(a)
        if f: return f(n)&((1<<8*n)-1)
        if 0xf0000<=a<0x100000 or a>=0xe0000000: return int.from_bytes(bytes(s.io.get(a+i,0) for i in range(n)),'little')
        raise Halt(f"bad read {a:#x} pc={s.r[15]:#x}")
    def wr(s,a,v,n):
        a&=M; b=(v&((1<<8*n)-1)).to_bytes(n,'little')
        if s.rb<=a<s.rb+s.rl: s.ram[a-s.rb:a-s.rb+n]=b; return
        if 0xf0000<=a<0x100000 or a>=0xe0000000:
            for i in range(n): s.io[a+i]=b[i]
            f=s.mmio_w.get(a)
            if f: f(v,n)
            return
        raise Halt(f"bad write {a:#x} pc={s.r[15]:#x}")
    def nz(s,x): s.n=x>>31&1; s.z=int(x&M==0)
    def add(s,a,b,c=0,f=True):
        t=a+b+c; x=t&M
        if f: s.nz(x); s.c=int(t>M); s.v=((~(a^b)&(a^x))>>31)&1
        return x
    def sub(s,a,b,c=1,f=True): return s.add(a,b^M,c,f)
    def cond(s,c):
        n,z,cc,v=s.n,s.z,s.c,s.v
        return [z,not z,cc,not cc,n,not n,v,not v,cc and not z,(not cc) or z,n==v,n!=v,(not z) and n==v,z or n!=v][c]
    def call(s,addr,*args,limit=30_000_000,sp=0x2fff0):
        s.r[13]=sp
        for i,a in enumerate(args[:4]): s.r[i]=a
        s.r[14]=0xfffffff1; s.run(addr,limit); return s.r[0]
    def run(s,addr,limit=30_000_000):
        s.r[15]=addr&~1; k=0
        while s.r[15]!=0xfffffff0:
            h=s.hooks.get(s.r[15])
            if h:
                x=h(s)
                if x is not None: s.r[0]=x&M; s.r[15]=s.r[14]&~1; continue
            s.step(); k+=1
            if k>limit: raise Halt(f"limit pc={s.r[15]:#x}")
        s.count+=k
    def step(s):
        r=s.r; pc=r[15]; i=s.rd(pc,2); r[15]=pc+2; t=i>>11; d=i&7; m=i>>3&7; im8=i&255
        if t<3:
            sh=i>>6&31; x=r[m]
            if t==0:
                if sh: s.c=x>>(32-sh)&1; x=x<<sh&M
            elif t==1:
                sh=sh or 32; s.c=x>>(sh-1)&1; x=x>>sh if sh<32 else 0
            else:
                sh=sh or 32; q=x-(1<<32) if x>>31 else x; s.c=q>>(sh-1)&1; x=(q>>sh)&M
            r[d]=x; s.nz(x)
        elif t==3:
            o=i>>6&7; b=o if i>>10&1 else r[o]
            r[d]=s.sub(r[m],b) if i>>9&1 else s.add(r[m],b)
        elif t<8:
            q=i>>8&7
            if t==4: r[q]=im8; s.nz(im8)
            elif t==5: s.sub(r[q],im8)
            elif t==6: r[q]=s.add(r[q],im8)
            else: r[q]=s.sub(r[q],im8)
        elif i>>10==16:
            o=i>>6&15; a,b=r[d],r[m]
            if o==0: a&=b
            elif o==1: a^=b
            elif o in(2,3,4,7):
                n=b&255
                if n:
                    if o==2: s.c=(a>>(32-n)&1) if n<=32 else 0; a=a<<n&M if n<32 else 0
                    elif o==3: s.c=(a>>(n-1)&1) if n<=32 else 0; a=a>>n if n<32 else 0
                    elif o==4: q=a-(1<<32) if a>>31 else a; n=min(n,32); s.c=q>>(n-1)&1; a=(q>>n)&M
                    else: n&=31; a=((a>>n)|(a<<(32-n)))&M if n else a; s.c=a>>31
            elif o==5: r[d]=s.add(a,b,s.c); return
            elif o==6: r[d]=s.sub(a,b,s.c); return
            elif o==8: s.nz(a&b); return
            elif o==9: r[d]=s.sub(0,b); return
            elif o==10: s.sub(a,b); return
            elif o==11: s.add(a,b); return
            elif o==12: a|=b
            elif o==13: a=a*b&M
            elif o==14: a&=~b&M
            else: a=~b&M
            r[d]=a; s.nz(a)
        elif i>>10==17:
            o=i>>8&3; dd=d|(i>>4&8); mm=i>>3&15; b=r[mm]+(2 if mm==15 else 0)
            if o==0:
                x=(r[dd]+(2 if dd==15 else 0)+b)&M; r[dd]=x&~1 if dd==15 else x
            elif o==1: s.sub(r[dd],b)
            elif o==2: r[dd]=b&~1 if dd==15 else b
            else:
                if i>>7&1: r[14]=(pc+2)|1
                r[15]=b&~1 if b<0xfffffff0 else 0xfffffff0
        elif t==9: r[i>>8&7]=s.rd(((pc+4)&~3)+im8*4,4)
        elif i>>12==5:
            a=r[m]+r[i>>6&7]; o=i>>9&7
            if o==0: s.wr(a,r[d],4)
            elif o==1: s.wr(a,r[d],2)
            elif o==2: s.wr(a,r[d],1)
            elif o==3: x=s.rd(a,1); r[d]=(x-256)&M if x>127 else x
            elif o==4: r[d]=s.rd(a,4)
            elif o==5: r[d]=s.rd(a,2)
            elif o==6: r[d]=s.rd(a,1)
            else: x=s.rd(a,2); r[d]=(x-65536)&M if x>32767 else x
        elif t in(12,13,14,15,16,17):
            n={6:4,7:1,8:2}[t>>1]; a=r[m]+(i>>6&31)*n
            if t&1: r[d]=s.rd(a,n)
            else: s.wr(a,r[d],n)
        elif t==18: s.wr(r[13]+im8*4,r[i>>8&7],4)
        elif t==19: r[i>>8&7]=s.rd(r[13]+im8*4,4)
        elif t==20: r[i>>8&7]=((pc+4)&~3)+im8*4
        elif t==21: r[i>>8&7]=(r[13]+im8*4)&M
        elif i>>12==11:
            o=i>>8&15
            if o==0: r[13]+=(-1 if i&128 else 1)*(i&127)*4
            elif o==2:
                x=r[m]; k=i>>6&3
                r[d]=[((x&0xffff)^0x8000)-0x8000&M,((x&255)^128)-128&M,x&0xffff,x&255][k]
            elif o in(4,5):
                L=[q for q in range(8) if i>>q&1]+([14] if o&1 else []); r[13]-=4*len(L)
                for k,q in enumerate(L): s.wr(r[13]+4*k,r[q],4)
            elif o in(12,13):
                L=[q for q in range(8) if i>>q&1]+([15] if o&1 else [])
                for q in L:
                    x=s.rd(r[13],4); r[13]+=4; r[q]=(x&~1 if x<0xfffffff0 else 0xfffffff0) if q==15 else x
            elif o==10:
                x=r[m]; b=x.to_bytes(4,'little'); r[d]=int.from_bytes(b,'big') if i>>6&3==0 else (b[0]<<8|b[1]|b[2]<<24|b[3]<<16)
            elif o in(15,6): pass
            else: raise Halt(f"op {i:#x} at {pc:#x}")
        elif t in(24,25):
            q=i>>8&7; a=r[q]; L=[k for k in range(8) if im8>>k&1]
            for k in L:
                if t==25: r[k]=s.rd(a,4)
                else: s.wr(a,r[k],4)
                a+=4
            if not(t==25 and q in L): r[q]=a&M
        elif i>>12==13:
            c=i>>8&15
            if c>=14: raise Halt(f"udf/svc {pc:#x}")
            if s.cond(c): r[15]=pc+4+((im8^128)-128)*2
        elif t==28: r[15]=pc+4+(((i&0x7ff)^0x400)-0x400)*2
        elif t==30:
            j=s.rd(pc+2,2)
            if j>>14!=3 or not j>>12&1: r[15]=pc+4; return   # msr/dsb etc.
            S=i>>10&1; I1=1-((j>>13&1)^S); I2=1-((j>>11&1)^S)
            o=(S<<24)|(I1<<23)|(I2<<22)|((i&0x3ff)<<12)|((j&0x7ff)<<1); o-=(S<<25)
            r[14]=(pc+4)|1; r[15]=pc+4+o
        else: raise Halt(f"op {i:#x} at {pc:#x}")
