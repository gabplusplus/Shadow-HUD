// Fast ARMv6-M (Cortex-M0) emulator with just enough of the keyboard's hardware to run the
// vendor firmware offline: LCD on SPI port 1, 8 MB picture flash on SPI port 2, serial output.
// It has no access to the real keyboard. Python drives it through chip.py.
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#define FL 0x60000
#define NORSZ 0x800000
typedef uint32_t u32; typedef uint8_t u8; typedef uint64_t u64;
typedef struct { u32 type, addr, len; } Ev;                 // 1 erase, 2 program, 3 read
typedef struct {
  u32 r[16]; u32 n,z,c,v,primask,in_irq; u64 count,cycles,next_irq,irq_period; u32 irq_handler, idle_pc, idle_flag;
  u32 fault, fault_addr, rom_calls, last_rom, bl_writes; u32 spi_cost, uart_cost;
  u8 flash[FL], ram[0x10000], io[0x40000], ppb[0x1000], brk[FL/2];
  u8 nor[NORSZ]; u8 nbuf[8192]; u32 nlen;
  u32 lx,ly,x0,x1,y0,y1; u8 lcmd; u32 lpos; int lhi; uint16_t fb[256][256]; u64 lcd_bytes, lcd_hash, io_hash; u32 oob;
  Ev *ev; u32 nev, cev; u8 *tx; u32 ntx, ctx; u32 min_sp; u32 fetch_bad;
} M;
M *m_new(void){ M*m=calloc(1,sizeof(M)); memset(m->flash,0xff,FL); memset(m->nor,0xff,NORSZ); m->spi_cost=48; m->uart_cost=480; m->min_sp=~0u; return m; }
void m_free(M*m){ free(m->ev); free(m->tx); free(m); }
M *m_clone(M*s){ M*m=malloc(sizeof(M)); memcpy(m,s,sizeof(M)); m->ev=malloc((s->cev+1)*sizeof(Ev)); memcpy(m->ev,s->ev,s->nev*sizeof(Ev)); m->tx=malloc(s->ctx+1); memcpy(m->tx,s->tx,s->ntx); return m; }
#define PTR(f,name) u8 *m_##name(M*m){ return (u8*)m->f; }
PTR(flash,flash) PTR(ram,ram) PTR(io,io) PTR(nor,nor) PTR(brk,brk) PTR(ev,ev) PTR(tx,tx) PTR(fb,fb) PTR(r,regs)
u64 m_get(M*m,int w){ switch(w){case 0:return m->count;case 1:return m->cycles;case 2:return m->nev;case 3:return m->ntx;case 4:return m->lcd_bytes;case 5:return m->lcd_hash;
  case 6:return m->io_hash;case 7:return m->fault;case 8:return m->fault_addr;case 9:return m->rom_calls;case 10:return m->last_rom;case 11:return m->oob;case 12:return m->min_sp;case 13:return m->in_irq;case 14:return m->next_irq;} return 0; }
void m_set(M*m,int w,u64 v){ switch(w){case 0:m->irq_handler=v;break;case 1:m->irq_period=v;break;case 2:m->next_irq=v;break;case 3:m->idle_pc=v;break;case 4:m->idle_flag=v;break;
  case 5:m->nev=0;break;case 6:m->ntx=0;break;case 7:m->lcd_bytes=0;m->lcd_hash=m->io_hash=1469598103934665603ull;break;case 8:m->spi_cost=v;break;case 9:m->cycles=v;break;case 10:m->min_sp=~0u;break;case 11:m->fault=0;break;case 12:m->uart_cost=v;break;} }
static void ev(M*m,u32 t,u32 a,u32 l){ if(m->nev==m->cev){m->cev=m->cev*2+256;m->ev=realloc(m->ev,m->cev*sizeof(Ev));} m->ev[m->nev++]=(Ev){t,a,l}; }
static void txb(M*m,u8 b){ if(m->ntx==m->ctx){m->ctx=m->ctx*2+8192;m->tx=realloc(m->tx,m->ctx);} m->tx[m->ntx++]=b; }
#define H(h,x) ((h)=((h)^(x))*1099511628211ull)
static void lcd(M*m,int dc,u8 b){
  H(m->lcd_hash,(u32)dc<<8|b); m->lcd_bytes++;
  if(!dc){ m->lcmd=b; m->lpos=0; m->lhi=-1; if(b==0x2c){m->lx=m->x0;m->ly=m->y0;} return; }
  if(m->lcmd==0x2b||m->lcmd==0x2a){ u32*a=m->lcmd==0x2b?&m->x0:&m->y0; u32*e=m->lcmd==0x2b?&m->x1:&m->y1;
    if(m->lpos<2)*a=(*a<<8|b)&0xffff; else if(m->lpos<4)*e=(*e<<8|b)&0xffff; m->lpos++; return; }
  if(m->lcmd==0x2c){ if(m->lhi<0){m->lhi=b;return;} uint16_t p=m->lhi<<8|b; m->lhi=-1;
    if(m->lx>m->x1||m->lx>255||m->ly>255){m->oob++;return;}
    m->fb[m->lx][m->ly]=p; if(++m->ly>m->y1){m->ly=m->y0;m->lx++;} } }
static void norend(M*m){ u8*b=m->nbuf; if(m->nlen>=4){ u32 a=(b[1]<<16|b[2]<<8|b[3])&(NORSZ-1);
    if(b[0]==0x20){a&=~0xfffu;memset(m->nor+a,0xff,4096);ev(m,1,a,4096);}
    else if(b[0]==2){for(u32 i=0;i<m->nlen-4;i++)m->nor[(a&~255u)|((a+i)&255)]&=b[4+i];ev(m,2,a,m->nlen-4);}
    else if(b[0]==0xd8||b[0]==0x52||b[0]==0xc7||b[0]==0x60)ev(m,1,a,0xffffffff);} m->nlen=0; }
static u32 rd(M*m,u32 a,int n); static void wr(M*m,u32 a,u32 v,int n);
static u32 g32(u8*p){u32 v;memcpy(&v,p,4);return v;}
static void spi(M*m,int port){ u32 b=0x38800+port*0x100; u32 tx=g32(m->io+b),rx=g32(m->io+b+4),ln=g32(m->io+b+8),tl=ln>>16,rl=ln&0xffff; if(port!=1&&port!=2)return;
  m->cycles+=(u64)(tl+rl)*m->spi_cost;
  if(port==1){int dc=m->io[0x3870a]&1;for(u32 i=0;i<tl;i++)lcd(m,dc,rd(m,tx+i,1));return;}
  u8 h[4]={0};for(u32 i=0;i<tl;i++){u8 x=rd(m,tx+i,1);if(i<4)h[i]=x;if(!rl&&m->nlen<sizeof m->nbuf)m->nbuf[m->nlen++]=x;}
  if(rl){u32 a=(h[1]<<16|h[2]<<8|h[3])&(NORSZ-1);if(h[0]==3)ev(m,3,a,rl);for(u32 i=0;i<rl;i++)wr(m,rx+i,h[0]==3?m->nor[(a+i)&(NORSZ-1)]:0,1);} }
static u32 rd(M*m,u32 a,int n){ u8*p;
  if(a-0x20000<0x10000)p=m->ram+a-0x20000; else if(a-0x01000000<FL)p=m->flash+a-0x01000000;
  else if(a-0xc0000<0x40000){ if((a&0xffff0ff)==0xf8010&&((a>>8)&0xf)>=8&&((a>>8)&0xf)<=0xc){return 1;} if(a==0xc8043)return 0x80; p=m->io+a-0xc0000; }
  else if(a-0xe000e000<0x1000)p=m->ppb+a-0xe000e000; else {if(!m->fault){m->fault=1;m->fault_addr=a;}return 0;}
  return n==1?p[0]:n==2?p[0]|p[1]<<8:g32(p); }
static void wr(M*m,u32 a,u32 v,int n){ u8*p;
  if(a-0x20000<0x10000)p=m->ram+a-0x20000;
  else if(a-0xc0000<0x40000){ p=m->io+a-0xc0000; H(m->io_hash,a);H(m->io_hash,v); memcpy(p,&v,n);
    if((a&0xffff0ff)==0xf800f&&(v&0x80)){int k=((a>>8)&0xf)-8; if(k==1||k==2)spi(m,k); else if(k==3){u32 b=0x38b00,t=g32(m->io+b),l=g32(m->io+b+8)>>16;for(u32 i=0;i<l;i++)txb(m,rd(m,t+i,1));m->cycles+=(u64)l*m->uart_cost;m->io[b+10]=m->io[b+11]=0;}}
    if(a==0xf871e){if(v&1)norend(m);else m->nlen=0;} return; }
  else if(a-0xe000e000<0x1000)p=m->ppb+a-0xe000e000; else {if(!m->fault){m->fault=2;m->fault_addr=a;}return;}
  memcpy(p,&v,n); }
static u32 adc(M*m,u32 a,u32 b,u32 c){u64 t=(u64)a+b+c;u32 x=t;m->n=x>>31;m->z=!x;m->c=t>>32;m->v=(~(a^b)&(a^x))>>31;return x;}
#define NZ(x) (m->n=(u32)(x)>>31,m->z=!(x))
static int cond(M*m,int c){int k;switch(c>>1){case 0:k=m->z;break;case 1:k=m->c;break;case 2:k=m->n;break;case 3:k=m->v;break;case 4:k=m->c&&!m->z;break;case 5:k=m->n==m->v;break;default:k=!m->z&&m->n==m->v;}return c&1?!k:k;}
static void irq(M*m,u32 h){ u32 sp=(m->r[13]-32)&~4u,al=((m->r[13]-32)&4)>>2; u32 psr=m->n<<31|m->z<<30|m->c<<29|m->v<<28|al<<9; u32 f[8]={m->r[0],m->r[1],m->r[2],m->r[3],m->r[12],m->r[14],m->r[15],psr};
  for(int i=0;i<8;i++)wr(m,sp+4*i,f[i],4); m->r[13]=sp;m->r[14]=0xfffffff9;m->r[15]=h&~1u;m->in_irq=1;m->cycles+=16; }
static void eret(M*m){ u32 sp=m->r[13],f[8];for(int i=0;i<8;i++)f[i]=rd(m,sp+4*i,4); m->r[0]=f[0];m->r[1]=f[1];m->r[2]=f[2];m->r[3]=f[3];m->r[12]=f[4];m->r[14]=f[5];m->r[15]=f[6];
  m->n=f[7]>>31;m->z=f[7]>>30&1;m->c=f[7]>>29&1;m->v=f[7]>>28&1;m->r[13]=sp+32+((f[7]>>9&1)<<2);m->in_irq=0;m->cycles+=16; }
// 0 returned, 1 breakpoint, 2 instruction limit, 3 fault, 4 cycle limit
int m_run(M*m,u64 limit,u64 cyc_end,int skip){ u32*r=m->r; u64 end=m->count+limit;
  for(;;){ u32 pc=r[15];
    if(pc==0xfffffff0)return 0;
    if(pc==0xfffffff8){eret(m);continue;}
    if(m->count>=end)return 2;
    if(cyc_end&&m->cycles>=cyc_end&&!m->in_irq)return 4;
    if(m->irq_handler&&!m->in_irq&&!m->primask){ if(m->irq_period&&m->cycles>=m->next_irq){while(m->next_irq<=m->cycles)m->next_irq+=m->irq_period;irq(m,m->irq_handler);continue;}
      if(m->idle_pc==pc&&m->ram[m->idle_flag-0x20000]==0){ if(m->irq_period){m->cycles=m->next_irq;continue;} } }
    u32 off=pc-0x01000000;
    if(off>=FL){ if(pc<0x20000){m->rom_calls++;m->last_rom=pc;r[0]=0;r[15]=r[14]&~1u;m->count++;continue;} m->fault=4;m->fault_addr=pc;return 3; }
    if(m->brk[off>>1]&&!skip)return 1; skip=0;
    u32 i=m->flash[off]|m->flash[off+1]<<8; r[15]=pc+2; m->count++; m->cycles++; u32 t=i>>11,d=i&7,s=i>>3&7,im=i&255,q=i>>8&7,x,a;
    switch(t){
    case 0:x=r[s];{u32 h=i>>6&31;if(h){m->c=x>>(32-h)&1;x<<=h;}r[d]=x;NZ(x);}break;
    case 1:{u32 h=i>>6&31;x=r[s];if(!h){m->c=x>>31;x=0;}else{m->c=x>>(h-1)&1;x>>=h;}r[d]=x;NZ(x);}break;
    case 2:{u32 h=i>>6&31;int32_t y=r[s];if(!h){m->c=(u32)y>>31;y>>=31;}else{m->c=(y>>(h-1))&1;y>>=h;}r[d]=y;NZ(r[d]);}break;
    case 3:{u32 o=i>>6&7,b=i&0x400?o:r[o];r[d]=i&0x200?adc(m,r[s],~b,1):adc(m,r[s],b,0);}break;
    case 4:r[q]=im;NZ(im);break; case 5:adc(m,r[q],~im,1);break; case 6:r[q]=adc(m,r[q],im,0);break; case 7:r[q]=adc(m,r[q],~im,1);break;
    case 8: if(!(i&0x400)){u32 o=i>>6&15,A=r[d],B=r[s],h=B&255;switch(o){
        case 0:A&=B;break;case 1:A^=B;break;
        case 2:if(h){m->c=h<=32?A>>(32-h)&1:0;A=h<32?A<<h:0;}break;
        case 3:if(h){m->c=h<=32?A>>(h-1)&1:0;A=h<32?A>>h:0;}break;
        case 4:if(h){if(h>31){m->c=A>>31;A=(int32_t)A>>31;}else{m->c=A>>(h-1)&1;A=(int32_t)A>>h;}}break;
        case 5:r[d]=adc(m,A,B,m->c);goto done;case 6:r[d]=adc(m,A,~B,m->c);goto done;
        case 7:if(h){h&=31;if(h)A=A>>h|A<<(32-h);m->c=A>>31;}break;
        case 8:NZ(A&B);goto done;case 9:r[d]=adc(m,0,~B,1);goto done;case 10:adc(m,A,~B,1);goto done;case 11:adc(m,A,B,0);goto done;
        case 12:A|=B;break;case 13:A*=B;break;case 14:A&=~B;break;default:A=~B;}
        r[d]=A;NZ(A);}
      else{u32 o=i>>8&3,D=d|(i>>4&8),S=i>>3&15,B=r[S]+(S==15?2:0);
        if(o==0){x=r[D]+(D==15?2:0)+B;r[D]=D==15?x&~1u:x;}else if(o==1)adc(m,r[D]+(D==15?2:0),~B,1);else if(o==2)r[D]=D==15?B&~1u:B;
        else{if(!(B&1)&&B<0xfffffff0){m->fault=5;m->fault_addr=pc;return 3;}if(i&0x80)r[14]=(pc+2)|1;r[15]=B&~1u;m->cycles+=2;}}break;
    case 9:r[q]=rd(m,((pc+4)&~3u)+im*4,4);m->cycles++;break;
    case 10:case 11:a=r[s]+r[i>>6&7];m->cycles++;switch(i>>9&7){case 0:if(a&3)goto ua;wr(m,a,r[d],4);break;case 1:if(a&1)goto ua;wr(m,a,r[d]&0xffff,2);break;case 2:wr(m,a,r[d]&255,1);break;case 3:r[d]=(int8_t)rd(m,a,1);break;
        case 4:if(a&3)goto ua;r[d]=rd(m,a,4);break;case 5:if(a&1)goto ua;r[d]=rd(m,a,2);break;case 6:r[d]=rd(m,a,1);break;default:if(a&1)goto ua;r[d]=(int16_t)rd(m,a,2);}break;
    case 12:a=r[s]+(i>>6&31)*4;if(a&3)goto ua;wr(m,a,r[d],4);m->cycles++;break; case 13:a=r[s]+(i>>6&31)*4;if(a&3)goto ua;r[d]=rd(m,a,4);m->cycles++;break;
    case 14:wr(m,r[s]+(i>>6&31),r[d]&255,1);m->cycles++;break; case 15:r[d]=rd(m,r[s]+(i>>6&31),1);m->cycles++;break;
    case 16:a=r[s]+(i>>6&31)*2;if(a&1)goto ua;wr(m,a,r[d]&0xffff,2);m->cycles++;break; case 17:a=r[s]+(i>>6&31)*2;if(a&1)goto ua;r[d]=rd(m,a,2);m->cycles++;break;
    case 18:wr(m,r[13]+im*4,r[q],4);m->cycles++;break; case 19:r[q]=rd(m,r[13]+im*4,4);m->cycles++;break;
    case 20:r[q]=((pc+4)&~3u)+im*4;break; case 21:r[q]=r[13]+im*4;break;
    case 22:case 23:{u32 o=i>>8&15;
        if(o==0){r[13]+=(i&128?-1:1)*(int)((i&127)*4);}
        else if(o==2){x=r[s];switch(i>>6&3){case 0:r[d]=(int16_t)x;break;case 1:r[d]=(int8_t)x;break;case 2:r[d]=x&0xffff;break;default:r[d]=x&255;}}
        else if(o==4||o==5){int n=__builtin_popcount(i&0x1ff);u32 p=r[13]-=4*n;for(int k=0;k<8;k++)if(i>>k&1){wr(m,p,r[k],4);p+=4;}if(i&0x100)wr(m,p,r[14],4);m->cycles+=n;}
        else if(o==12||o==13){u32 p=r[13];for(int k=0;k<8;k++)if(i>>k&1){r[k]=rd(m,p,4);p+=4;m->cycles++;}if(i&0x100){x=rd(m,p,4);p+=4;if(!(x&1)&&x<0xfffffff0){m->fault=5;m->fault_addr=pc;return 3;}r[13]=p;r[15]=x&~1u;m->cycles+=4;}else r[13]=p;}
        else if(o==10){x=r[s];u32 k=i>>6&3;r[d]=k==0?__builtin_bswap32(x):k==1?((x>>8&0xff00ff)|(x&0xff00ff)<<8):(u32)(int16_t)__builtin_bswap16(x);}
        else if(o==6){if((i&0xffef)==0xb662)m->primask=i>>4&1;}
        else if(o!=15){m->fault=6;m->fault_addr=pc;return 3;}}
        if(r[13]<m->min_sp)m->min_sp=r[13];break;
    case 24:a=r[q];if(a&3)goto ua;for(int k=0;k<8;k++)if(i>>k&1){wr(m,a,r[k],4);a+=4;m->cycles++;}r[q]=a;break;
    case 25:a=r[q];if(a&3)goto ua;{u32 L=im;for(int k=0;k<8;k++)if(L>>k&1){r[k]=rd(m,a,4);a+=4;m->cycles++;}if(!(L>>q&1))r[q]=a;}break;
    case 26:case 27:{int c=i>>8&15;if(c>=14){m->fault=6;m->fault_addr=pc;return 3;}if(cond(m,c)){r[15]=pc+4+(int8_t)im*2;m->cycles+=2;}}break;
    case 28:r[15]=pc+4+(((int32_t)(i<<21))>>20);m->cycles+=2;break;
    case 30:{u32 j=m->flash[off+2]|m->flash[off+3]<<8;if((j&0xd000)!=0xd000){r[15]=pc+4;break;}
        u32 S=i>>10&1,I1=1-((j>>13&1)^S),I2=1-((j>>11&1)^S);int32_t o=S<<24|I1<<23|I2<<22|(i&0x3ff)<<12|(j&0x7ff)<<1;o-=S<<25;r[14]=(pc+4)|1;r[15]=pc+4+o;m->cycles+=3;}break;
    default:m->fault=6;m->fault_addr=pc;return 3; }
    done: if(m->fault)return 3; continue;
    ua: m->fault=7;m->fault_addr=pc;return 3; } }
void m_irq(M*m,u32 h){irq(m,h);}
