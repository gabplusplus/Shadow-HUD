exec(open(__import__('sys').argv[2]+'/screen_test.py').read())
# Can the firmware's OWN routines paint straight from the RAM page buffer, with no flash traffic?
import random
c,nor,lcd=build(); random.seed(2)
W,H=96,160; frame=bytes(random.randrange(256) for _ in range(W*H*2))
c.call(0x10106be,0,0,W,H)                       # vendor "set window"
print("window bytes:",[(('data' if dc else 'cmd'),b.hex()) for dc,b in lcd])
lcd.clear()
for p in range(8):
    pg=frame[p*4096:(p+1)*4096]; send(c,0x21,bytes([2,p+1])+pg.ljust(4096,b'\0'))
    c.wr(0x220e8+0x1d,0,1)                      # what a patch would do: clear "write to flash"
    k=c.count; c.call(0x101068a,0x21105,len(pg)); k=c.count-k   # vendor "push bytes to LCD"
    c.call(0x10147ce)
got=b''.join(b for dc,b in lcd if dc)
print("LCD received exact frame:",got==frame,"| flash operations:",len(nor.log),"| CPU instr per 4KB push:",k)
