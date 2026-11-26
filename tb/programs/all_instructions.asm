# Broadcast distinct high/low halfwords to all four 32-bit lanes.
li r1, 0, 3
li r1, 1, 2
bcw r1, r1
li r2, 0, 5
li r2, 1, 4
bcw r2, r2
li r3, 0, 7
li r3, 1, 6
bcw r3, r3

# Adjacent producer of rs3, a one-gap producer of rs2, and an older rs1.
li r28, 0, 11
li r29, 0, 13
simals r30, r1, r28, r29

simals r4, r1, r2, r3
simahs r5, r1, r2, r3
simsls r6, r1, r2, r3
simshs r7, r1, r2, r3
slmals r8, r1, r2, r3
slmahs r9, r1, r2, r3
slmsls r10, r1, r2, r3
slmshs r11, r1, r2, r3

nop
absdb r12, r1, r2
au r13, r1, r2
cnt1w r14, r1
ahs r15, r1, r2
and r16, r1, r2
bcw r17, r1
maxws r18, r1, r2
minws r19, r1, r2
mlhu r20, r1, r2
# This producer matches the constant field of MLHCU, which is unused as a source.
li r31, 0, 9
mlhcu r21, r1, 31
or r22, r1, r2
cntlz r23, r1
rotw r24, r1, r2
sfwu r25, r1, r2
sfhs r26, r1, r2
