; SPDX-License-Identifier: GPL-3.0-or-later
; The test boot program of this repository (written here, not Atari's boot ROM and not derived from it): 512 bytes for $FE00-$FFFF.
; It starts the timers of a 60 Hz display, selects page 0 of the cartridge with the strobe sequence of the Lynx hardware, reads
; the first 256 bytes of the cartridge to $0200 and jumps there. The reset vector is at $FFFC (the last bytes of the 512).
        .cpu "65c02"
        * = $FE00
reset   sei
        cld
        ldx #$ff
        txs
        lda #$9e
        sta $fd00       ; TIM0BKUP: 159 ticks of 1 us = one line
        lda #$18
        sta $fd01       ; TIM0CTLA: count, reload, 1 MHz
        lda #$68
        sta $fd08       ; TIM2BKUP: 105 lines a frame
        lda #$1f
        sta $fd09       ; TIM2CTLA: count, reload, linked to timer 0
        lda #$03
        sta $fd8a       ; IODIR
        lda #$00
        sta $fd8b       ; IODAT bit 1 = 0: the address bit shifted in
        ldx #8
strobe  lda #$01
        sta $fd87       ; SYSCTL1 b0 = 1: shift one address bit in
        lda #$00
        sta $fd87
        dex
        bne strobe
        ldy #0
rd      lda $fcb2       ; RCART0: next byte of the page
        sta $0200,y
        iny
        bne rd
        lda #$02
        sta $fd8b       ; IODAT bit 1 = 1: the next address bit shifted in is a 1: page 1 (the counter restarts at 0)
        lda #$01
        sta $fd87
        lda #$00
        sta $fd87
        ldy #0
rd2     lda $fcb2       ; the second page
        sta $0300,y
        iny
        bne rd2
        jmp $0200
        .fill $fffa-*, $ff
        .word reset     ; NMI
        .word reset     ; RESET
        .word reset     ; IRQ
