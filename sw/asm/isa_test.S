/* isa_test.S - self-checking test of every RV32I and RV32M instruction.
 *
 * Each test loads operands, executes one instruction, and compares the result
 * with an expected value worked out by hand from the RISC-V specification.
 * x31 holds the number of the test being run. On the first mismatch the
 * program writes that number to the EXIT register (non-zero = fail); if all
 * tests pass it writes 0.
 *
 * Besides single instructions it checks the situations a pipeline gets wrong:
 * back-to-back dependencies (forwarding), load-use, store followed by load of
 * the same word, taken branches/jumps (flushing), writes to x0, and
 * multiply/divide results consumed immediately.
 *
 * Registers: x1, x2 operands, x3 result, x4 expected value, x31 test number.
 */
#define EXIT_ADDR 0x20000008

    .macro TRR num, inst, res, a, b      /* register-register op */
    li      x31, \num
    li      x1, \a
    li      x2, \b
    \inst   x3, x1, x2
    li      x4, \res
    bne     x3, x4, fail
    .endm

    .macro TRI num, inst, res, a, imm    /* register-immediate op */
    li      x31, \num
    li      x1, \a
    \inst   x3, x1, \imm
    li      x4, \res
    bne     x3, x4, fail
    .endm

    .macro TBR num, inst, a, b, taken    /* branch: taken=1 must skip addi */
    li      x31, \num
    li      x1, \a
    li      x2, \b
    li      x3, 0
    \inst   x1, x2, 1f
    addi    x3, x3, 1
1:  li      x4, 1-\taken
    bne     x3, x4, fail
    .endm

    .macro TLD num, inst, res, off       /* load from tdat + off */
    li      x31, \num
    la      x1, tdat
    \inst   x3, \off(x1)
    li      x4, \res
    bne     x3, x4, fail
    .endm

    .section .text.start, "ax"
    .globl _start
_start:
    /* ---------------- ADD / SUB ---------------- */
    TRR  1, add, 0x00000000, 0x00000000, 0x00000000
    TRR  2, add, 0x00000002, 0x00000001, 0x00000001
    TRR  3, add, 0x0000000a, 0x00000003, 0x00000007
    TRR  4, add, 0x80000000, 0x7fffffff, 0x00000001
    TRR  5, add, 0x00000000, 0xffffffff, 0x00000001
    TRR  6, add, 0x00000000, 0x80000000, 0x80000000
    TRR  7, sub, 0x00000000, 0x00000001, 0x00000001
    TRR  8, sub, 0xfffffffc, 0x00000003, 0x00000007
    TRR  9, sub, 0x7fffffff, 0x80000000, 0x00000001
    TRR 10, sub, 0x00000001, 0x00000000, 0xffffffff

    /* ---------------- shifts ---------------- */
    TRR 11, sll, 0x00000001, 0x00000001, 0
    TRR 12, sll, 0x80000000, 0x00000001, 31
    TRR 13, sll, 0xffffff80, 0xffffffff, 7
    TRR 14, sll, 0x48484000, 0x21212121, 14
    TRR 15, sll, 0x42424242, 0x21212121, 0xffffffe1   /* only low 5 bits used */
    TRR 16, srl, 0x40000000, 0x80000000, 1
    TRR 17, srl, 0x00000001, 0x80000000, 31
    TRR 18, srl, 0x01ffffff, 0xffffffff, 7
    TRR 19, srl, 0x00008484, 0x21212121, 14
    TRR 20, sra, 0xc0000000, 0x80000000, 1
    TRR 21, sra, 0xffffffff, 0x80000000, 31
    TRR 22, sra, 0x00000000, 0x7fffffff, 31
    TRR 23, sra, 0xff030303, 0x81818181, 7
    TRR 24, sra, 0xc0c0c0c0, 0x81818181, 0xffffffe1
    TRI 25, slli, 0x80000000, 0x00000001, 31
    TRI 26, slli, 0x48484000, 0x21212121, 14
    TRI 27, srli, 0x00000001, 0x80000000, 31
    TRI 28, srli, 0x00008484, 0x21212121, 14
    TRI 29, srai, 0xffffffff, 0x80000000, 31
    TRI 30, srai, 0x00000001, 0x7fffffff, 30
    TRI 31, srai, 0xff030303, 0x81818181, 7

    /* ---------------- compares ---------------- */
    TRR 32, slt,  0, 0x00000000, 0x00000000
    TRR 33, slt,  1, 0x00000003, 0x00000007
    TRR 34, slt,  0, 0x00000007, 0x00000003
    TRR 35, slt,  1, 0x80000000, 0x00000000
    TRR 36, slt,  0, 0x00000000, 0x80000000
    TRR 37, slt,  1, 0xffffffff, 0x00000001
    TRR 38, sltu, 0, 0xffffffff, 0x00000001
    TRR 39, sltu, 1, 0x00000001, 0xffffffff
    TRR 40, sltu, 0, 0x80000000, 0x7fffffff
    TRI 41, slti, 1, 0x80000000, 0
    TRI 42, slti, 0, 0x00000000, -1
    TRI 43, slti, 1, 0xffffffff, 0
    TRI 44, sltiu, 1, 0x00000000, -1         /* imm -1 = 0xffffffff unsigned */
    TRI 45, sltiu, 0, 0xffffffff, 1

    /* ---------------- logic ---------------- */
    TRR 46, xor, 0xf00ff00f, 0xff00ff00, 0x0f0f0f0f
    TRR 47, or,  0xff0fff0f, 0xff00ff00, 0x0f0f0f0f
    TRR 48, and, 0x0f000f00, 0xff00ff00, 0x0f0f0f0f
    TRI 49, xori, 0xff00f00f, 0x00ff0f00, -241    /* 0xf0f sign-extends */
    TRI 50, ori,  0xffffff0f, 0xff00ff00, -241
    TRI 51, andi, 0xff00ff00, 0xff00ff00, -241
    TRI 52, andi, 0x00000700, 0x0ff00ff0, 0x70f

    /* ---------------- addi ---------------- */
    TRI 53, addi, 0x80000000, 0x7fffffff, 1
    TRI 54, addi, 0xffffffff, 0x00000000, -1
    TRI 55, addi, 0x800007ff, 0x80000000, 2047
    TRI 56, addi, 0xfffff800, 0x00000000, -2048

    /* ---------------- LUI / AUIPC ---------------- */
    li      x31, 57
    lui     x3, 0x80000
    li      x4, 0x80000000
    bne     x3, x4, fail
    li      x31, 58
    lui     x3, 0xfffff
    srai    x3, x3, 12
    li      x4, -1
    bne     x3, x4, fail
    li      x31, 59
1:  auipc   x3, 0
    la      x4, 1b
    bne     x3, x4, fail
    li      x31, 60
1:  auipc   x3, 1
    la      x4, 1b
    li      x5, 0x1000
    add     x4, x4, x5
    bne     x3, x4, fail

    /* ---------------- branches ---------------- */
    TBR  61, beq,  5, 5, 1
    TBR  62, beq,  5, 6, 0
    TBR  63, bne,  5, 6, 1
    TBR  64, bne,  5, 5, 0
    TBR  65, blt, -1, 1, 1
    TBR  66, blt,  1, -1, 0
    TBR  67, blt,  3, 3, 0
    TBR  68, bge,  3, 3, 1
    TBR  69, bge, -1, 1, 0
    TBR  70, bge,  1, -1, 1
    TBR  71, bltu, 1, -1, 1          /* -1 = 0xffffffff is large unsigned */
    TBR  72, bltu, -1, 1, 0
    TBR  73, bgeu, -1, 1, 1
    TBR  74, bgeu, 1, -1, 0
    TBR  75, bgeu, 7, 7, 1
    /* backward branch: sum 1..100 = 5050 */
    li      x31, 76
    li      x1, 0
    li      x2, 100
1:  add     x1, x1, x2
    addi    x2, x2, -1
    bnez    x2, 1b
    li      x4, 5050
    bne     x1, x4, fail

    /* ---------------- JAL / JALR ---------------- */
    li      x31, 77
    jal     x1, 1f
2:  j       fail                     /* must be skipped */
1:  la      x4, 2b                   /* link = address after the jal */
    bne     x1, x4, fail
    li      x31, 78
    la      x2, 1f
    jalr    x1, 0(x2)
2:  j       fail
1:  la      x4, 2b
    bne     x1, x4, fail
    li      x31, 79                  /* target bit 0 must be cleared */
    la      x2, 1f
    jalr    x0, 1(x2)
    j       fail
1:  li      x31, 80                  /* rd == rs1: target uses the old value */
    la      x5, 1f
    jalr    x5, 0(x5)
2:  j       fail
1:  la      x4, 2b
    bne     x5, x4, fail
    li      x31, 81                  /* jump over several instructions */
    li      x3, 0
    j       1f
    addi    x3, x3, 1
    addi    x3, x3, 1
    addi    x3, x3, 1
1:  bnez    x3, fail

    /* ---------------- loads ---------------- */
    TLD  82, lb,  0xffffffff, 0
    TLD  83, lb,  0x00000000, 1
    TLD  84, lb,  0xffffffff, 2
    TLD  85, lb,  0x00000000, 3
    TLD  86, lbu, 0x000000ff, 0
    TLD  87, lbu, 0x000000ff, 2
    TLD  88, lh,  0x000000ff, 0
    TLD  89, lh,  0x000000ff, 2
    TLD  90, lb,  0xffffffff, 5
    TLD  91, lbu, 0x000000ff, 7
    TLD  92, lh,  0xffffff00, 4
    TLD  93, lhu, 0x0000ff00, 4
    TLD  94, lh,  0xffffff00, 6
    TLD  95, lw,  0x00ff00ff, 0
    TLD  96, lw,  0xff00ff00, 4
    TLD  97, lw,  0x0ff00ff0, 8
    TLD  98, lw,  0xf00ff00f, 12
    TLD  99, lb,  0xfffffff0, 8
    TLD 100, lbu, 0x0000000f, 9
    TLD 101, lh,  0x00000ff0, 10
    TLD 102, lhu, 0x00000ff0, 8
    TLD 103, lb,  0xfffffff0, 15
    TLD 104, lh,  0xfffff00f, 14
    TLD 105, lhu, 0x0000f00f, 14
    li      x31, 106                 /* negative offset */
    la      x1, tdat+4
    lw      x3, -4(x1)
    li      x4, 0x00ff00ff
    bne     x3, x4, fail

    /* ---------------- stores ---------------- */
    li      x31, 107
    la      x1, tst
    li      x2, 0x12345678
    sw      x2, 0(x1)
    li      x2, 0xaabbccdd
    sb      x2, 1(x1)                /* only 0xdd is stored */
    lw      x3, 0(x1)
    li      x4, 0x1234dd78
    bne     x3, x4, fail
    li      x31, 108
    li      x2, 0x9999beef
    sh      x2, 2(x1)
    lw      x3, 0(x1)
    li      x4, 0xbeefdd78
    bne     x3, x4, fail
    li      x31, 109
    sh      x2, 0(x1)
    sb      x0, 3(x1)
    lw      x3, 0(x1)
    li      x4, 0x00efbeef
    bne     x3, x4, fail
    li      x31, 110
    lbu     x3, 2(x1)
    li      x4, 0xef
    bne     x3, x4, fail
    li      x31, 111
    lh      x3, 0(x1)
    li      x4, 0xffffbeef
    bne     x3, x4, fail

    /* ---------------- pipeline hazards ---------------- */
    li      x31, 112                 /* dependency chain, distance 1 */
    li      x1, 1
    addi    x2, x1, 1
    addi    x3, x2, 1
    add     x5, x3, x2
    add     x6, x5, x3
    li      x4, 8
    bne     x6, x4, fail
    li      x31, 113                 /* distances 2 and 3 */
    li      x1, 5
    nop
    add     x2, x1, x1
    nop
    nop
    add     x3, x2, x1
    li      x4, 15
    bne     x3, x4, fail
    li      x31, 114                 /* both operands forwarded from different stages */
    li      x1, 3
    li      x2, 4
    sub     x3, x2, x1
    li      x4, 1
    bne     x3, x4, fail
    li      x31, 115                 /* store then load same word, then load-use */
    la      x10, tst
    li      x1, 0x1234
    sw      x1, 4(x10)
    lw      x2, 4(x10)
    addi    x3, x2, 1
    li      x4, 0x1235
    bne     x3, x4, fail
    li      x31, 116                 /* load-use into both operands and a store */
    lw      x5, 4(x10)
    add     x6, x5, x5
    li      x4, 0x2468
    bne     x6, x4, fail
    li      x31, 117
    lw      x7, 4(x10)
    sw      x7, 8(x10)               /* load result used as store data */
    lw      x8, 8(x10)
    bne     x8, x1, fail
    li      x31, 118                 /* load result used as next load's base */
    la      x11, ptr
    lw      x12, 0(x11)
    lw      x13, 0(x12)
    li      x4, 0x00ff00ff
    bne     x13, x4, fail
    li      x31, 119                 /* load-use into a branch */
    lw      x5, 4(x10)
    beq     x5, x1, 1f
    j       fail
1:  li      x31, 120                 /* store byte then load word immediately */
    sb      x0, 4(x10)
    lw      x3, 4(x10)
    li      x4, 0x1200
    bne     x3, x4, fail
    li      x31, 121                 /* forwarded value into jalr */
    la      x5, 1f
    addi    x5, x5, 0
    jalr    x0, 0(x5)
    j       fail
1:

    /* ---------------- x0 ---------------- */
    li      x31, 122
    addi    x0, x0, 5
    add     x3, x0, x0
    bnez    x3, fail
    li      x31, 123                 /* must not forward a write to x0 */
    li      x1, 7
    add     x0, x1, x1
    add     x3, x0, x1
    li      x4, 7
    bne     x3, x4, fail
    li      x31, 124
    lw      x0, 0(x10)
    add     x3, x0, x0
    bnez    x3, fail

    /* ---------------- RV32M ---------------- */
    TRR 125, mul,    21,         3,          7
    TRR 126, mul,    1,          0xffffffff, 0xffffffff
    TRR 127, mul,    0x80000000, 0x80000000, 0xffffffff
    TRR 128, mul,    0x23456780, 0x12345678, 0x10
    TRR 129, mul,    1,          0x7fffffff, 0x7fffffff
    TRR 130, mulh,   0,          0xffffffff, 0xffffffff
    TRR 131, mulh,   0x40000000, 0x80000000, 0x80000000
    TRR 132, mulh,   0xffffffff, 0x80000000, 1
    TRR 133, mulh,   0x3fffffff, 0x7fffffff, 0x7fffffff
    TRR 134, mulh,   0,          3,          7
    TRR 135, mulh,   0xffffffff, 0xfffffffd, 7
    TRR 136, mulhsu, 0xffffffff, 0xffffffff, 0xffffffff
    TRR 137, mulhsu, 0x80000000, 0x80000000, 0xffffffff
    TRR 138, mulhsu, 1,          2,          0x80000000
    TRR 139, mulhsu, 0x7ffffffe, 0x7fffffff, 0xffffffff
    TRR 140, mulhu,  0xfffffffe, 0xffffffff, 0xffffffff
    TRR 141, mulhu,  1,          0x80000000, 2
    TRR 142, mulhu,  0,          3,          7
    TRR 143, mulhu,  1,          0xffffffff, 2
    TRR 144, div,    3,          20,         6
    TRR 145, div,    0xfffffffd, -20,        6
    TRR 146, div,    0xfffffffd, 20,         -6
    TRR 147, div,    3,          -20,        -6
    TRR 148, div,    0x80000000, 0x80000000, -1
    TRR 149, div,    0xffffffff, 20,         0
    TRR 150, div,    0xffffffff, -20,        0
    TRR 151, div,    0,          0,          5
    TRR 152, divu,   3,          20,         6
    TRR 153, divu,   0x2aaaaaa7, 0xffffffec, 6
    TRR 154, divu,   0xffffffff, 20,         0
    TRR 155, divu,   0,          0x80000000, 0xffffffff
    TRR 156, divu,   0xffffffff, 0xffffffff, 1
    TRR 157, rem,    2,          20,         6
    TRR 158, rem,    0xfffffffe, -20,        6
    TRR 159, rem,    2,          20,         -6
    TRR 160, rem,    0xfffffffe, -20,        -6
    TRR 161, rem,    0,          0x80000000, -1
    TRR 162, rem,    20,         20,         0
    TRR 163, rem,    0xffffffec, -20,        0
    TRR 164, remu,   2,          20,         6
    TRR 165, remu,   2,          0xffffffec, 6
    TRR 166, remu,   20,         20,         0
    TRR 167, remu,   0x80000000, 0x80000000, 0xffffffff

    li      x31, 168                 /* M results consumed immediately */
    li      x1, 6
    li      x2, 7
    mul     x3, x1, x2
    addi    x3, x3, 1                /* 43 */
    mul     x5, x3, x3               /* 1849 */
    div     x6, x5, x1               /* 308 */
    rem     x7, x5, x1               /* 1 */
    add     x8, x6, x7
    li      x4, 309
    bne     x8, x4, fail
    li      x31, 169                 /* load feeding a multiply */
    la      x1, tdat
    lw      x2, 0(x1)                /* 0x00ff00ff */
    mul     x3, x2, x2
    li      x4, 0x00ff00ff
    mul     x5, x4, x4
    bne     x3, x5, fail
    /* Product reuse: MULH followed by MUL/MULHU/MULHSU on the same operands
     * must give the same answers as when each is computed from scratch. */
    li      x31, 170
    li      x1, 0x12345678
    li      x2, 0x9abcdef0
    li      x9, 3
    mul     x0, x9, x9               /* make sure nothing is cached */
    mul     x20, x1, x2
    mul     x0, x9, x9
    mulh    x21, x1, x2
    mul     x0, x9, x9
    mulhu   x22, x1, x2
    mul     x0, x9, x9
    mulhsu  x23, x1, x2
    mulh    x24, x1, x2              /* back-to-back, same operands */
    mul     x25, x1, x2
    mulhu   x26, x1, x2
    mulhsu  x27, x1, x2
    mul     x28, x1, x2
    bne     x20, x25, fail
    bne     x20, x28, fail
    bne     x21, x24, fail
    bne     x22, x26, fail
    bne     x23, x27, fail
    li      x31, 171                 /* the sign must matter: mulh != mulhu here */
    beq     x21, x22, fail

pass:
    li      t0, EXIT_ADDR
    sw      x0, 0(t0)
1:  j       1b

fail:
    li      t0, EXIT_ADDR
    sw      x31, 0(t0)
1:  j       1b

    .section .data
    .align 4
tdat:   .word 0x00ff00ff, 0xff00ff00, 0x0ff00ff0, 0xf00ff00f
tst:    .word 0, 0, 0, 0
ptr:    .word tdat
