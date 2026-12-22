NOT             ; ra = 0xFFFFFFFF (-1)
SETCAC          ; cache[0] = 0xFFFFFFFF (idx = rb = 0)
SETMEM          ; mem[0x000] = 0xFFFFFFFF (rb=0 がアドレス)
READCA          ; ra = cache[0] (0xFFFFFFFF)
PUSH            ; stack[0] = 0xFFFFFFFF
POP             ; ra = 0xFFFFFFFF
READMB          ; addr = ra (0xFFFFFFFF -> 下位12bitは 0xFFF) -> rb = mem[0xFFF]
ADD             ; ra = ra + rb
SUB             ; ra = ra - rb
MUL             ; ra = ra * rb
HLT

.org 0x010
const_1:
    .word 1
const_3:
    .word 3
const_10:
    .word 10
