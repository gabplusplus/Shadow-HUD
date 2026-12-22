exec(open(__import__('sys').argv[2]+'/screen_test.py').read())
# How is update mode entered? Serial 0x3F -> app writes flag, resets
c,nor,lcd=build(); ev=[]
c.hooks[0x1014dc8]=lambda s:(ev.append(('erase',hex(s.r[0]))),0)[1]
c.hooks[0x1014e88]=lambda s:(ev.append(('write flag',hex(s.r[0]),bytes(s.rd(s.r[1]+i,1) for i in range(4)).hex())),0)[1]
def rb(s):
    for i,x in enumerate(b'\xaa\x55\xaa\x55'): s.wr(s.r[1]+i,x,1)
    return 0
c.hooks[0x1014e1c]=rb
def rst(s): ev.append('RESET'); raise Halt('reset')
c.hooks[0x1014506]=rst; c.hooks[0x101346c]=lambda s:0; c.hooks[0x10142d8]=lambda s:0
try: print("reply",send(c,0x3f)); c.call(0x1012182)
except Halt as e: pass
print(ev)
# which serial commands does the screen app answer?
c,nor,lcd=build(); c.hooks[0x1012182]=lambda s:0
for cmd in range(256):
    if cmd in(0x21,): continue
    c.wr(0x23560,0,4); r=send(c,cmd,b'\0'*10)
    if r!='00000000' and not r.endswith('7f'): print(hex(cmd),r,end='; ')
print()
