; SPDX-License-Identifier: GPL-3.0-or-later
; The test cartridge of this repository (written here): loaded to $0200 by boot.s. It draws a known picture and plays four known tones.
; Picture (160 x 102, 4 bits a pixel, 80 bytes a line at $2000): the colour index of the pixel in column x, line y is
; ((x / 8) + (y / 8)) and 15, both pixels of a byte alike. The palette: green = index, red = (index * 5) and 15, blue = 15 - index.
; Tones: square waves on the four voices, f = 16e6 / (128 * (TBACK + 1) * 2).
        .cpu "65c02"
.weak
VARIANT = 0                     ; 64tass -D VARIANT=1: the second test cartridge (the layer2 bench loads one after the other)
.endweak
        * = $0200
start   ldx #15
pal     txa
        sta $fda0,x             ; GREEN n
        lda bluered,x
        sta $fdb0,x             ; BLUERED n
        dex
        bpl pal
        lda #$00
        sta $20
        lda #$20
        sta $21                 ; pointer to the frame buffer
        stz $22                 ; line
yloop   lda $22
        lsr
        lsr
        lsr
        sta $23                 ; y / 8
        ldy #0
bloop   tya
        lsr
        lsr                     ; byte / 4 = pixel x / 8
        clc
        adc $23
.if VARIANT
        eor #$0f                ; the second test cartridge: the other half of the palette
.endif
        and #$0f
        sta $24
        asl
        asl
        asl
        asl
        ora $24
        sta ($20),y
        iny
        cpy #80
        bne bloop
        clc
        lda $20
        adc #80
        sta $20
        bcc nc
        inc $21
nc      inc $22
        lda $22
        cmp #102
        bne yloop
        lda #$00
        sta $fd94               ; DISPADR $2000
        lda #$20
        sta $fd95
        lda #$09
        sta $fd92               ; DISPCTL: DMA on, colour
        ; four voices
        ldx #0
        ldy #0
voice   lda #$7f
        sta $fd20,x             ; VOL
        lda #$01
        sta $fd21,x             ; SHFTFB: one tap, bit 0, the output toggles each time
        lda tback,y
        sta $fd24,x             ; TBACK
        lda #$1b
        sta $fd25,x             ; CTL: enable, reload, 8 us tick
        txa
        clc
        adc #8
        tax
        iny
        cpy #4
        bne voice
        jmp eeprom
; ---- the EEPROM of the cartridge (93C46, 8 bit organisation): the Lynx's wiring: the chip's clock is bit 1 of the cartridge address counter (a read of $FCB2
; counts it up), its select bit 7, its data in IODAT bit 4 (IODIR bit 4 = 1), its data out IODAT bit 4 read (IODIR bit 4 = 0). SYSCTL1 b0 = 1 resets the counter.
; Four results are put in the last line of the picture ($3F90..$3F93): a byte written and read back, a byte written and read back, the same byte erased and read
; back, a byte written with the write disabled and read back (it must still be what the test put there before).
eeprom  lda #$13
        sta $fd8a               ; IODIR: bit 4 out (data in of the chip)
        jsr cs_on
        lda #$00
        ldy #$c0
        jsr cmd                 ; EWEN: 00 11xxxxx
        jsr cs_off
        lda #$40                ; WRITE address 0 = $77
        ldy #$00
        ldx #$77
        jsr wr
        lda #$40                ; WRITE address 1 = $33
        ldy #$02
        ldx #$33
        jsr wr
        lda #$00
        jsr rd8                 ; READ address 0
        sta $3f90
        lda #$02
        jsr rd8                 ; READ address 1
        sta $3f91
        jsr cs_on               ; ERASE address 1
        lda #$c0
        ldy #$02
        jsr cmd
        jsr cs_off
        jsr ready
        lda #$02
        jsr rd8
        sta $3f92
        jsr cs_on               ; EWDS: 00 00xxxxx
        lda #$00
        ldy #$00
        jsr cmd
        jsr cs_off
        lda #$40                ; WRITE address 2 = $11 (the write is disabled)
        ldy #$04
        ldx #$11
        jsr wr
        lda #$04
        jsr rd8
        sta $3f93
        sta $3f94               ; a marker: the sequence is done
; ---- ComLynx (T399): nothing is plugged in, so the byte sent comes back. Timer 4 is the bit clock; the echo goes to $3F97, 0 when none came in time
        lda #$01
        sta $fd10               ; TIM4BKUP
        lda #$18
        sta $fd11               ; TIM4CTLA: count, reload, 1 MHz
        lda #$0c
        sta $fd8c               ; SERCTL: open collector, errors cleared
        lda $fd8d               ; nothing is waiting in SERDAT
        lda #$a5
        sta $fd8d
        ldy #0
ser1    lda $fd8c
        and #$40                ; RXRDY
        bne ser2
        dey
        bne ser1
        beq ser3                ; no echo: A = 0
ser2    lda $fd8d
ser3    sta $3f97
here    lda $fcb0               ; the pad as the machine sees it, for the bench: JOYSTICK and SWITCHES to the last line of the picture ($3F95, $3F96)
        sta $3f95
        lda $fcb1
        sta $3f96
        jmp here
; the counter to 0, the chip not selected
cs_off  lda #$01
        sta $fd87
        lda #$00
        sta $fd87
        rts
; the chip selected: counter to 128 (the clock bit is 0 again after every 4 reads)
cs_on   jsr cs_off
        ldy #128
cson1   lda $fcb2
        dey
        bne cson1
        rts
; one clock: A = $10 or $00 the data in, then four reads (the counter's bit 1 rises once)
bitout  sta $fd8b
        ldy #4
bo1     lda $fcb2
        dey
        bne bo1
        rts
; X bits of $30, most significant first
sendn   asl $30
        lda #$00
        bcc sn1
        lda #$10
sn1     jsr bitout
        dex
        bne sendn
        rts
; start bit, the 2 opcode bits of A (left aligned), the 7 address bits of Y (left aligned)
cmd     sta $32
        sty $33
        lda #$10
        jsr bitout
        lda $32
        sta $30
        ldx #2
        jsr sendn
        lda $33
        sta $30
        ldx #7
        jsr sendn
        rts
; the chip's ready: select it, data pin an input, wait for it to go high
ready   jsr cs_on
        lda #$03
        sta $fd8a
rdy1    lda $fd8b
        and #$10
        beq rdy1
        lda #$13
        sta $fd8a
        jmp cs_off
; a write: A = opcode (left aligned), Y = address (left aligned), X = the byte
wr      stx $34
        sty $36
        pha
        jsr cs_on
        pla
        ldy $36
        jsr cmd
        lda $34
        sta $30
        ldx #8
        jsr sendn
        jsr cs_off
        jmp ready
; a read: A = the address (left aligned), result in A
rd8     sta $36
        jsr cs_on
        ldy $36
        lda #$80
        jsr cmd
        lda #$03
        sta $fd8a               ; the data pin an input
        lda #$00
        sta $35
        ldx #8
rd1     lda #$00
        jsr bitout
        lda $fd8b
        and #$10
        clc
        beq rd2
        sec
rd2     rol $35
        dex
        bne rd1
        lda #$13
        sta $fd8a
        jsr cs_off
        lda $35
        rts
bluered .for i = 0, i < 16, i += 1
        .byte ((15-i)<<4)|((i*5)&15)
        .next
tback   .byte 61, 30, 122, 90
