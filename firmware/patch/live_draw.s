@ Live-draw patch for the Epomaker Shadow-X screen chip, firmware 1.07.
@
@ Adds a "live mode" in which image pages sent over USB are painted straight from
@ RAM to the LCD. Nothing in this file writes or erases flash.
@
@ Live mode is on only while the last "prepare upload" command (USB 0xA5) carried
@ the box bytes 'H','U','D','1'. A real picture never does: its right edge would be
@ left of its left edge. The firmware stores the box as left, top, width, height,
@ so the marker is kept in RAM as 48 55 fc dc. That RAM is zeroed at power-on.
@
@ Each 4096-byte page describes one rectangle on its own:
@   0  'H' 'L'
@   2  check    u16 LE: a += byte, b += a, over bytes 4 .. 12+length-1; keep b
@   4  op       0 draw, 1 leave live mode now, anything else: keep-alive only
@   5  0
@   6  length   u16 LE: bytes of pixel data, 0..4084
@   8  x, y, w, h
@  12  pixel data, column by column, RGB565 big-endian, packed:
@        00..7f  n:  n+1 pixels follow
@        80..ff  n:  the next pixel is repeated n-126 times (2..129)
@ A page that fails any check is ignored.
@
@ build.py assembles this, appends it to the vendor image and redirects three
@ 4-byte spots in the vendor code to the hook_* routines. All three lie behind the
@ vendor's own "a page arrived", "an upload is running" and "upload finished" checks:
@ from power-on until the Mac sends a picture or asks for live mode, nothing in this
@ file runs. If it ever crashed, unplugging the keyboard would bring back a screen
@ that starts and can be restored over USB (emulator/test_dormant.py).

    .syntax unified
    .cpu    cortex-m0
    .thumb
    .text

@ Vendor routines (bit 0 set: Thumb)
    .equ LCD_WINDOW,     0x010106be + 1     @ (x, y, w, h)
    .equ LCD_PUSH,       0x0101068a + 1     @ (bytes, count)
    .equ FINISH_ACK,     0x010127de + 1     @ tail of the "finish" handler: reply only

@ Vendor RAM
    .equ RAM_PICTURE,    0x00021068         @ +48 idle ticks, +50 selected, +54 shown picture
    .equ RAM_PROGRESS,   0x000210b5         @ two "redraw progress bar" flags
    .equ RAM_BOX,        0x000210c1         @ left, top, width, height of the upload
    .equ RAM_PAGE_STATE, 0x000210e8         @ +14 page number
    .equ RAM_PAGE,       0x00021105         @ the 4096-byte page
    .equ RAM_SETTINGS,   0x000220e8
    .equ RAM_NORMAL,     0x00022107         @ 0 while an upload is running
    .equ RAM_REDRAW,     0x00022108         @ +5 reload settings, +f redraw
    .equ RAM_SCREEN,     0x00022128         @ +1 awake, +f what is on screen
    .equ BACKLIGHT,      0x000f8723

    .equ HEADER,         12
    .equ PAGE_SIZE,      4096
    .equ LCD_W,          96
    .equ LCD_H,          160
    .equ IDLE_LIMIT,     10000              @ ticks without a valid page before leaving

    .global hook_page, hook_progress, hook_finish

@ Z set if live mode is on. Changes r0, r1.
is_live:
    ldr     r0, =RAM_BOX
    ldrb    r1, [r0, #0]
    cmp     r1, #0x48
    bne     1f
    ldrb    r1, [r0, #1]
    cmp     r1, #0x55
    bne     1f
    ldrb    r1, [r0, #2]
    cmp     r1, #0xfc
    bne     1f
    ldrb    r1, [r0, #3]
    cmp     r1, #0xdc
1:  bx      lr

@ Page consumer (main loop), after "page ready" was cleared and before any flash work.
@ Replaces: ldr r4, =RAM_PAGE_STATE / ldr r0, [r4, #0x14]
@ Returning page number 0 makes the vendor code stop there.
hook_page:
    push    {r5, r6, r7, lr}
    bl      is_live
    beq     1f
    ldr     r4, =RAM_PAGE_STATE
    ldr     r0, [r4, #0x14]
    pop     {r5, r6, r7, pc}
1:  bl      live_page
    ldr     r4, =RAM_PAGE_STATE
    movs    r0, #0
    pop     {r5, r6, r7, pc}

@ Changes r0-r7.
live_page:
    push    {lr}
    ldr     r1, =RAM_PICTURE                @ undo the picture selection made on page arrival
    ldr     r0, [r1, #0x54]
    str     r0, [r1, #0x50]

    ldr     r1, =RAM_NORMAL                 @ page arrival cleared this; if it is set again,
    ldrb    r0, [r1]                        @ the vendor code has already gone back to normal
    cmp     r0, #0
    bne     .Lout

    ldr     r5, =RAM_PAGE
    ldrb    r0, [r5, #0]
    cmp     r0, #'H'
    bne     .Lout
    ldrb    r0, [r5, #1]
    cmp     r0, #'L'
    bne     .Lout
    ldrb    r6, [r5, #7]
    lsls    r6, r6, #8
    ldrb    r0, [r5, #6]
    orrs    r6, r0                          @ r6 = data length
    ldr     r0, =PAGE_SIZE - HEADER
    cmp     r6, r0
    bhi     .Lout

    adds    r6, r6, r5
    adds    r6, #HEADER                     @ r6 = end of data, for good
    movs    r0, #0
    movs    r1, #0
    adds    r2, r5, #4
1:  ldrb    r3, [r2]
    adds    r0, r0, r3
    adds    r1, r1, r0
    adds    r2, r2, #1
    cmp     r2, r6
    blo     1b
    uxth    r1, r1
    ldrb    r2, [r5, #3]
    lsls    r2, r2, #8
    ldrb    r0, [r5, #2]
    orrs    r2, r0
    cmp     r1, r2
    bne     .Lout

    ldr     r1, =RAM_PICTURE                @ a valid page restarts the idle clock
    movs    r0, #0
    str     r0, [r1, #0x48]

    ldrb    r0, [r5, #4]
    cmp     r0, #1
    beq     .Lleave
    cmp     r0, #0
    bne     .Lout

    ldrb    r0, [r5, #8]
    ldrb    r1, [r5, #9]
    ldrb    r2, [r5, #10]
    ldrb    r3, [r5, #11]
    cmp     r2, #0
    beq     .Lout
    cmp     r3, #0
    beq     .Lout
    adds    r7, r0, r2
    cmp     r7, #LCD_W
    bhi     .Lout
    adds    r7, r1, r3
    cmp     r7, #LCD_H
    bhi     .Lout
    mov     r7, r2
    muls    r7, r3, r7                      @ r7 = pixels left to draw
    ldr     r4, =LCD_WINDOW
    blx     r4
    adds    r5, #HEADER                     @ r5 = next data byte

.Lnext:
    cmp     r7, #0
    beq     .Ldrawn
    cmp     r5, r6
    bhs     .Ldrawn
    ldrb    r4, [r5]
    adds    r5, r5, #1
    cmp     r4, #0x80
    bhs     .Lrepeat

    adds    r4, r4, #1
    cmp     r4, r7
    bls     1f
    mov     r4, r7
1:  subs    r7, r7, r4
    lsls    r1, r4, #1
    subs    r0, r6, r5
    cmp     r1, r0
    bhi     .Ldrawn                         @ data cut short
    mov     r0, r5
    adds    r5, r5, r1
    ldr     r3, =LCD_PUSH
    blx     r3
    b       .Lnext

.Lrepeat:
    subs    r4, #126
    cmp     r4, r7
    bls     1f
    mov     r4, r7
1:  subs    r7, r7, r4
    subs    r0, r6, r5
    cmp     r0, #2
    blo     .Ldrawn
2:  mov     r0, r5
    movs    r1, #2
    ldr     r3, =LCD_PUSH
    blx     r3
    subs    r4, r4, #1
    bne     2b
    adds    r5, r5, #2
    b       .Lnext

.Ldrawn:
    ldr     r1, =RAM_SCREEN                 @ the normal page is no longer on screen
    movs    r0, #0xff
    strb    r0, [r1, #0xf]
    ldr     r1, =BACKLIGHT                  @ same value the vendor code uses after drawing
    movs    r0, #0x3f
    strb    r0, [r1]
.Lout:
    pop     {pc}
.Lleave:
    bl      leave_live
    pop     {pc}

@ Ask the vendor code to reload its settings and repaint its own page. Reads flash only.
@ Changes r0, r1.
leave_live:
    ldr     r1, =RAM_SCREEN
    movs    r0, #0xff
    strb    r0, [r1, #0xf]
    subs    r1, #RAM_SCREEN - RAM_REDRAW
    movs    r0, #1
    strb    r0, [r1, #0xf]
    strb    r0, [r1, #5]
    bx      lr

@ Progress bar (main loop, only while an upload is running).
@ Replaces: ldr r0, =RAM_SETTINGS / adds r0, #0x40
@ The next instruction reads byte 1 of what is returned and skips drawing if it is 0.
hook_progress:
    push    {r4, lr}
    bl      is_live
    beq     1f
    ldr     r0, =RAM_SCREEN
    pop     {r4, pc}
1:  ldr     r1, =RAM_PROGRESS
    movs    r0, #0
    strb    r0, [r1, #0]
    strb    r0, [r1, #1]
    ldr     r1, =RAM_PICTURE
    ldr     r0, [r1, #0x48]
    ldr     r1, =IDLE_LIMIT
    cmp     r0, r1
    blo     2f
    bl      leave_live
2:  adr     r0, .Lzero
    pop     {r4, pc}
    .p2align 2
.Lzero:
    .word   0

@ "Finish upload" command (tick interrupt), sent by the main chip when pages stop.
@ Replaces: ldr r1, =RAM_SETTINGS / movs r0, #1
@ In live mode: reply only, so no picture record and no settings save (a flash erase).
hook_finish:
    mov     r2, lr
    bl      is_live
    beq     1f
    ldr     r1, =RAM_SETTINGS
    movs    r0, #1
    bx      r2
1:  movs    r5, #0
    ldr     r0, =FINISH_ACK
    bx      r0

    .pool
    .end
