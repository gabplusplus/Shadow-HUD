exec(open(__import__('sys').argv[2]+'/screen_test.py').read())
import random
c,nor,lcd=build(); random.seed(1)
W,H=96,160; frame=bytes(random.randrange(256) for _ in range(W*H*2)); n=len(frame)
slot=2; delay=0x77
print("prepare 0x23 reply",send(c,0x23,bytes([1,delay])+(n).to_bytes(2,'little')+bytes([0,0,W,H])),"| delay stored:",hex(c.rd(0x20068+0x1040+0x1e,1)))
npg=(n+4095)//4096
for p in range(npg):
    pg=frame[p*4096:(p+1)*4096].ljust(4096,b'\0'); L0,F0=len(lcd),len(nor.log)
    k=c.count; rep=send(c,0x21,bytes([slot,p+1])+pg)
    inram=bytes(c.rd(0x21105+i,1) for i in range(4096))==pg
    a=(len(lcd)-L0,len(nor.log)-F0); c.call(0x10147ce)
    ev=nor.log[F0:]
    if p in(0,npg-1): print(f"page {p+1}: reply {rep} in RAM={inram} LCD/flash traffic before main loop={a} | then:",ev[0],ev[1],f"... {sum(1 for e in ev if e[0]=='prog')} programs")
F0=len(nor.log); print("finish 0x24 reply",send(c,0x24)); c.call(0x1014838); print("settings save after finish:",nor.log[F0:])
print("slot data in flash matches:",[hex(a) for a in range(0,0x800000,0x1000) if bytes(nor.m[a:a+4096])==frame[:4096]])
er=[e[1] for e in nor.log if e[0]=='erase']; print("erases this upload:",[hex(x) for x in er])
