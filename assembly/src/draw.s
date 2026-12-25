# Drawing: boxes with round corners, their edges and shadows, masks and pictures. Pixels are blue, green, red and alpha, a byte each, and
# the colours are multiplied by the alpha already. Colours that come in as arguments are 0xAARRGGBB and are not.
.include "macros.inc"

.section .bss
.balign 16
.globl fb, fb_w, fb_h, clip, opacity
fb: .skip 8                         # the picture that is drawn into
fb_w: .skip 4
fb_h: .skip 4
clip: .skip 16                      # nothing outside of this is touched: left, top, right, bottom
opacity: .skip 4                    # of everything that is drawn, 255 for full
.balign 16
row_cov: .skip 16384                # a row of a mask that is being made
corner: .skip 512                   # the rounded part of a row

.section .rodata
.balign 16
c128: .rept 8
    .short 128
    .endr
c255: .rept 8
    .short 255
    .endr
half: .float 0.5
one: .float 1
f255: .float 255
two: .float 2

.macro div255 x, t                  # each of eight products, rounded; xmm15 is c128
    paddw \x, xmm15
    movdqa \t, \x
    psrlw \t, 8
    paddw \x, \t
    psrlw \x, 8
.endm

# edi: a colour → eax: the same with the opacity of what is being drawn
leaf tint
    mov eax, edi
    mov ecx, [opacity]
    cmp ecx, 255
    je 1f
    shr eax, 24
    imul eax, ecx
    add eax, 128
    mov ecx, eax
    shr ecx, 8
    add eax, ecx
    shr eax, 8
    shl eax, 24
    and edi, 0xffffff
    or eax, edi
1:  ret

# rdi: pixels, esi: how many, edx: a colour
leaf blend_solid
    movdqa xmm15, [c128]
    movd xmm0, edx
    mov ecx, edx
    shr ecx, 24
    jz 9f
    or edx, 0xff000000
    movd xmm0, edx
    pxor xmm7, xmm7
    punpcklbw xmm0, xmm7
    punpcklqdq xmm0, xmm0
    movd xmm1, ecx
    pshuflw xmm1, xmm1, 0
    punpcklqdq xmm1, xmm1
    pmullw xmm0, xmm1
    div255 xmm0, xmm2               # what is added
    movdqa xmm3, [c255]
    psubw xmm3, xmm1                # what stays of the pixel below
    cmp ecx, 255
    jne 2f
    packuswb xmm0, xmm0
1:  sub esi, 4
    jl 11f
    movdqu [rdi], xmm0
    add rdi, 16
    jmp 1b
11: add esi, 4
    jz 9f
12: movd [rdi], xmm0
    add rdi, 4
    dec esi
    jnz 12b
9:  ret
2:  sub esi, 4
    jl 21f
    movdqu xmm4, [rdi]
    movdqa xmm5, xmm4
    punpcklbw xmm4, xmm7
    punpckhbw xmm5, xmm7
    pmullw xmm4, xmm3
    pmullw xmm5, xmm3
    div255 xmm4, xmm2
    div255 xmm5, xmm2
    paddw xmm4, xmm0
    paddw xmm5, xmm0
    packuswb xmm4, xmm5
    movdqu [rdi], xmm4
    add rdi, 16
    jmp 2b
21: add esi, 4
    jz 9b
22: movd xmm4, [rdi]
    punpcklbw xmm4, xmm7
    pmullw xmm4, xmm3
    div255 xmm4, xmm2
    paddw xmm4, xmm0
    packuswb xmm4, xmm4
    movd [rdi], xmm4
    add rdi, 4
    dec esi
    jnz 22b
    ret

# rdi: pixels, esi: how many, edx: a colour, rcx: for each, how much of it is covered
leaf blend_mask
    test esi, esi
    jle 9f
    movdqa xmm15, [c128]
    movdqa xmm6, [c255]
    pxor xmm7, xmm7
    mov eax, edx
    shr eax, 24
    movd xmm1, eax
    pshuflw xmm1, xmm1, 0
    punpcklqdq xmm1, xmm1           # its alpha
    or edx, 0xff000000
    movd xmm0, edx
    punpcklbw xmm0, xmm7
    punpcklqdq xmm0, xmm0           # its colours
1:  cmp esi, 4
    jl 3f
    mov eax, [rcx]
    test eax, eax
    jz 2f
    movd xmm2, eax
    punpcklbw xmm2, xmm7
    punpcklwd xmm2, xmm2            # m0 m0 m1 m1 m2 m2 m3 m3
    movdqa xmm3, xmm2
    punpckldq xmm2, xmm2
    punpckhdq xmm3, xmm3
    pmullw xmm2, xmm1
    pmullw xmm3, xmm1
    div255 xmm2, xmm8
    div255 xmm3, xmm8
    movdqu xmm4, [rdi]
    movdqa xmm5, xmm4
    punpcklbw xmm4, xmm7
    punpckhbw xmm5, xmm7
    movdqa xmm9, xmm6
    psubw xmm9, xmm2
    movdqa xmm10, xmm6
    psubw xmm10, xmm3
    pmullw xmm4, xmm9
    pmullw xmm5, xmm10
    pmullw xmm2, xmm0
    pmullw xmm3, xmm0
    div255 xmm4, xmm8
    div255 xmm5, xmm8
    div255 xmm2, xmm8
    div255 xmm3, xmm8
    paddw xmm4, xmm2
    paddw xmm5, xmm3
    packuswb xmm4, xmm5
    movdqu [rdi], xmm4
2:  add rdi, 16
    add rcx, 4
    sub esi, 4
    jnz 1b
    ret
3:  movzx eax, byte ptr [rcx]
    test eax, eax
    jz 4f
    movd xmm2, eax
    pshuflw xmm2, xmm2, 0
    pmullw xmm2, xmm1
    div255 xmm2, xmm8
    movd xmm4, [rdi]
    punpcklbw xmm4, xmm7
    movdqa xmm9, xmm6
    psubw xmm9, xmm2
    pmullw xmm4, xmm9
    pmullw xmm2, xmm0
    div255 xmm4, xmm8
    div255 xmm2, xmm8
    paddw xmm4, xmm2
    packuswb xmm4, xmm4
    movd [rdi], xmm4
4:  add rdi, 4
    inc rcx
    dec esi
    jnz 3b
9:  ret

# edi: x, esi: y → rax: that pixel
leaf pixel_at
    imul esi, [fb_w]
    add esi, edi
    movsxd rax, esi
    shl rax, 2
    add rax, [fb]
    ret

# edi: y, esi: from x, edx: to x, ecx: colour
leaf span
    cmp edi, [clip+4]
    jl 9f
    cmp edi, [clip+12]
    jge 9f
    cmp esi, [clip]
    cmovl esi, [clip]
    cmp edx, [clip+8]
    cmovg edx, [clip+8]
    sub edx, esi
    jle 9f
    mov r8d, edx
    xchg edi, esi
    call pixel_at
    mov rdi, rax
    mov esi, r8d
    mov edx, ecx
    jmp blend_solid
9:  ret
# edi: y, esi: from x, edx: how many, ecx: colour, r8: how much of each is covered
leaf mask_row
    cmp edi, [clip+4]
    jl 9f
    cmp edi, [clip+12]
    jge 9f
    add edx, esi
    mov eax, [clip]
    sub eax, esi
    jle 1f
    add esi, eax
    add r8, rax
1:  cmp edx, [clip+8]
    cmovg edx, [clip+8]
    sub edx, esi
    jle 9f
    mov r9d, edx
    xchg edi, esi
    call pixel_at
    mov rdi, rax
    mov esi, r9d
    mov edx, ecx
    mov rcx, r8
    jmp blend_mask
9:  ret

# Makes the clip smaller. edi, esi, edx, ecx: left, top, right, bottom. What it was goes to the 16 bytes at r8.
leaf clip_to
    movdqu xmm0, [clip]
    movdqu [r8], xmm0
    cmp edi, [clip]
    jle 1f
    mov [clip], edi
1:  cmp esi, [clip+4]
    jle 2f
    mov [clip+4], esi
2:  cmp edx, [clip+8]
    jge 3f
    mov [clip+8], edx
3:  cmp ecx, [clip+12]
    jge 4f
    mov [clip+12], ecx
4:  ret
# edi, esi, edx, ecx: a box → yes if something of it is inside the clip
leaf in_clip
    cmp edi, [clip+8]
    jge 1f
    cmp esi, [clip+12]
    jge 1f
    cmp edx, [clip]
    jle 1f
    cmp ecx, [clip+4]
    jle 1f
    mov eax, 1
    test eax, eax
    ret
1:  xor eax, eax
    ret

# A box with round corners. edi, esi, edx, ecx: left, top, right, bottom; xmm0: radius; r8d: colour, r9d: colour at its lower end;
# eax: what of it
.set FULL, 0
.set EDGE, 1                        # a line along its edge, r10d wide
.set SHINE, 2                       # a line where light falls on it from above
fn round_box, 14
    .set rb_x0, v0+4
    .set rb_y0, v0
    .set rb_x1, v1+4
    .set rb_y1, v1
    .set rb_r, v2+4
    .set rb_wide, v2
    .set rb_from, v3+4
    .set rb_to, v3
    .set rb_kind, v4+4
    .set rb_nc, v4                  # columns of a corner
    .set rb_dy, v5+4
    .set rb_line, v5                # the row is part of the straight edge above or below
    .set rb_color, v6+4
    .set rb_max, v6
    mov [rbp+rb_x0], edi
    mov [rbp+rb_y0], esi
    mov [rbp+rb_x1], edx
    mov [rbp+rb_y1], ecx
    mov [rbp+rb_kind], eax
    mov [rbp+rb_wide], r10d
    mov [rbp+rb_to], r9d
    mov [rbp+rb_from], r8d
    movss [rbp+rb_r], xmm0
    call in_clip
    jno 99f
    # a radius of more than half a side is a half circle
    mov eax, [rbp+rb_x1]
    sub eax, [rbp+rb_x0]
    mov ecx, [rbp+rb_y1]
    sub ecx, [rbp+rb_y0]
    cmp eax, ecx
    cmovg eax, ecx
    test eax, eax
    jle 99f
    cvtsi2ss xmm1, eax
    mulss xmm1, [half]
    minss xmm1, [rbp+rb_r]
    movss [rbp+rb_r], xmm1
    cvttss2si eax, xmm1
    cvtsi2ss xmm2, eax
    ucomiss xmm1, xmm2
    jbe 1f
    inc eax
1:  mov [rbp+rb_nc], eax
    mov r12d, [rbp+rb_y0]
    cmp r12d, [clip+4]
    cmovl r12d, [clip+4]
    mov eax, [rbp+rb_y1]
    cmp eax, [clip+12]
    cmovg eax, [clip+12]
    mov [rbp+rb_max], eax
2:  cmp r12d, [rbp+rb_max]
    jge 99f
    # its colour here
    mov edi, [rbp+rb_from]
    cmp edi, [rbp+rb_to]
    je 21f
    mov eax, r12d
    sub eax, [rbp+rb_y0]
    lea eax, [rax+rax+1]
    shl eax, 15
    mov ecx, [rbp+rb_y1]
    sub ecx, [rbp+rb_y0]
    xor edx, edx
    div ecx
    mov edx, eax                    # how far down, of 65536
    mov esi, [rbp+rb_to]
    call mix
    mov edi, eax
21: call tint
    mov [rbp+rb_color], eax
    # which part of the edge this row is
    mov eax, r12d
    sub eax, [rbp+rb_y0]
    mov ecx, [rbp+rb_y1]
    dec ecx
    sub ecx, r12d
    xor edx, edx
    cmp dword ptr [rbp+rb_kind], SHINE
    jne 22f
    test eax, eax
    sete dl
    jmp 23f
22: mov esi, eax
    cmp esi, ecx
    cmovg esi, ecx
    cmp esi, [rbp+rb_wide]
    setl dl
23: mov [rbp+rb_line], edx
    # how far above the centre of the corners, or below that of the lower ones
    cvtsi2ss xmm0, eax
    addss xmm0, [half]
    cvtsi2ss xmm1, ecx
    addss xmm1, [half]
    cmp dword ptr [rbp+rb_kind], SHINE
    je 24f
    minss xmm0, xmm1
24: movss xmm2, [rbp+rb_r]
    subss xmm2, xmm0
    movss [rbp+rb_dy], xmm2
    xorps xmm3, xmm3
    ucomiss xmm2, xmm3
    ja 5f
    # a row between the corners
    cmp dword ptr [rbp+rb_kind], FULL
    je 3f
    cmp dword ptr [rbp+rb_line], 0
    jne 3f
    cmp dword ptr [rbp+rb_kind], SHINE
    je 98f
    mov esi, [rbp+rb_x0]
    mov edx, esi
    add edx, [rbp+rb_wide]
    mov edi, r12d
    mov ecx, [rbp+rb_color]
    call span
    mov edx, [rbp+rb_x1]
    mov esi, edx
    sub esi, [rbp+rb_wide]
    mov edi, r12d
    mov ecx, [rbp+rb_color]
    call span
    jmp 98f
3:  mov edi, r12d
    mov esi, [rbp+rb_x0]
    mov edx, [rbp+rb_x1]
    mov ecx, [rbp+rb_color]
    call span
    jmp 98f
5:  # a row through two corners: what is covered of each pixel, by its distance from the centre
    xor ebx, ebx
    movss xmm6, [rbp+rb_r]
    movss xmm7, [half]
    movss xmm8, [one]
    xorps xmm9, xmm9
    movss xmm10, [rbp+rb_dy]
    mov r13d, [rbp+rb_nc]
51: cmp ebx, r13d
    jge 6f
    cvtsi2ss xmm0, ebx
    addss xmm0, xmm7
    movss xmm1, xmm6
    subss xmm1, xmm0                # how far left of the centre
    ucomiss xmm1, xmm9
    ja 52f
    mov eax, 255
    cmp dword ptr [rbp+rb_kind], FULL
    je 55f
    xor eax, eax
    cmp dword ptr [rbp+rb_line], 0
    mov ecx, 255
    cmovne eax, ecx
    jmp 55f
52: mulss xmm1, xmm1
    movss xmm2, xmm10
    mulss xmm2, xmm2
    addss xmm2, xmm1
    sqrtss xmm2, xmm2
    subss xmm2, xmm6                # how far outside of the arc
    movss xmm3, xmm7
    subss xmm3, xmm2
    maxss xmm3, xmm9
    minss xmm3, xmm8
    mov eax, [rbp+rb_kind]
    cmp eax, EDGE
    jb 54f
    ja 53f
    movss xmm4, xmm7
    addss xmm4, xmm2
    cvtsi2ss xmm5, dword ptr [rbp+rb_wide]
    addss xmm4, xmm5
    maxss xmm4, xmm9
    minss xmm4, xmm8
    mulss xmm3, xmm4
    jmp 54f
53: movss xmm2, xmm10               # without what the row above covers
    addss xmm2, xmm8
    mulss xmm2, xmm2
    addss xmm2, xmm1
    sqrtss xmm2, xmm2
    subss xmm2, xmm6
    movss xmm4, xmm7
    subss xmm4, xmm2
    maxss xmm4, xmm9
    minss xmm4, xmm8
    movss xmm5, xmm8
    subss xmm5, xmm4
    mulss xmm3, xmm5
54: mulss xmm3, [f255]
    cvtss2si eax, xmm3
55: mov [corner+rbx], al
    mov ecx, r13d
    add ecx, r13d
    dec ecx
    sub ecx, ebx
    mov [corner+rcx], al            # the right one is the same, seen in a mirror
    inc ebx
    jmp 51b
6:  mov edi, r12d
    mov esi, [rbp+rb_x0]
    mov edx, r13d
    mov ecx, [rbp+rb_color]
    mov r8d, offset corner
    call mask_row
    mov edi, r12d
    mov esi, [rbp+rb_x1]
    sub esi, r13d
    mov edx, r13d
    lea r8, [corner+r13]
    # (in a circle of an odd width both would have the column in the middle)
    mov eax, [rbp+rb_x0]
    add eax, r13d
    sub eax, esi
    jle 60f
    add esi, eax
    sub edx, eax
    add r8, rax
60: mov ecx, [rbp+rb_color]
    call mask_row
    cmp dword ptr [rbp+rb_kind], FULL
    je 61f
    cmp dword ptr [rbp+rb_line], 0
    je 98f
61: mov edi, r12d
    mov esi, [rbp+rb_x0]
    add esi, r13d
    mov edx, [rbp+rb_x1]
    sub edx, r13d
    mov ecx, [rbp+rb_color]
    call span
98: inc r12d
    jmp 2b
99: done

# edi, esi: two colours, edx: how much of the second, of 65536 → eax: between them
leaf mix
    movd xmm0, edi
    movd xmm1, esi
    pxor xmm7, xmm7
    punpcklbw xmm0, xmm7
    punpcklbw xmm1, xmm7
    shr edx, 1
    mov eax, 32767
    cmp edx, eax
    cmova edx, eax
    movd xmm2, edx
    pshuflw xmm2, xmm2, 0
    psubw xmm1, xmm0
    psllw xmm1, 4                   # (sixteenths, so that the product can be rounded)
    pmulhw xmm1, xmm2
    paddw xmm1, [c4]
    psraw xmm1, 3
    paddw xmm0, xmm1
    packuswb xmm0, xmm0
    movd eax, xmm0
    ret
.section .rodata
.balign 16
c4: .rept 8
    .short 4
    .endr

# rdi: a picture, esi, edx: its width and height, ecx, r8d: where to
fn blit, 4
    mov r12, rdi
    mov r13d, esi
    mov r14d, r8d                   # row
    mov r15d, ecx
    lea eax, [r8+rdx]
    mov [rbp+v0], eax
    cmp eax, [clip+12]
    jle 1f
    mov eax, [clip+12]
    mov [rbp+v0], eax
1:  # what is cut off on the left and above
    mov ebx, [clip]
    sub ebx, r15d
    mov eax, 0
    cmovl ebx, eax
    mov ecx, [clip+4]
    sub ecx, r14d
    jle 2f
    add r14d, ecx
    imul ecx, r13d
    movsxd rcx, ecx
    lea r12, [r12+rcx*4]
2:  mov eax, [clip+8]
    sub eax, r15d
    cmp eax, r13d
    cmovg eax, r13d
    sub eax, ebx
    jle 9f
    mov [rbp+v1], eax               # pixels of a row
3:  cmp r14d, [rbp+v0]
    jge 9f
    lea edi, [r15+rbx]
    mov esi, r14d
    call pixel_at
    mov rdi, rax
    lea rsi, [r12+rbx*4]
    mov edx, [rbp+v1]
    call blend_pixels
    movsxd rax, r13d
    lea r12, [r12+rax*4]
    inc r14d
    jmp 3b
9:  done
# rdi: pixels, rsi: those to put over them, edx: how many
leaf blend_pixels
    movdqa xmm15, [c128]
    movdqa xmm6, [c255]
    pxor xmm7, xmm7
    movd xmm5, dword ptr [opacity]
    pshuflw xmm5, xmm5, 0
1:  mov eax, [rsi]
    test eax, eax
    jz 3f
    movd xmm0, eax
    punpcklbw xmm0, xmm7
    pmullw xmm0, xmm5
    div255 xmm0, xmm2
    pshuflw xmm1, xmm0, 0xff
    movdqa xmm3, xmm6
    psubw xmm3, xmm1
    movd xmm4, [rdi]
    punpcklbw xmm4, xmm7
    pmullw xmm4, xmm3
    div255 xmm4, xmm2
    paddw xmm4, xmm0
    packuswb xmm4, xmm4
    movd [rdi], xmm4
3:  add rsi, 4
    add rdi, 4
    dec edx
    jnz 1b
    ret

# ---- shadows ----
# The blurred shape of a box with round corners, after Raph Levien: https://raphlinus.github.io/graphics/2020/04/21/blurred-rounded-rects.html
.set SHA_KEY, 0                     # width, height, radius, blur
.set SHA_AT, 16                     # what is covered: its upper left quarter, or as much of it as differs from the next pixel
.set SHA_COLS, 24
.set SHA_ROWS, 28
.set SHA_OUT, 32                    # how far it reaches beyond the box
.set SHA_USED, 40
.set SHA_BYTES, 48
.set SHADOWS, 32
.section .bss
.balign 16
shadows: .skip SHADOWS*SHA_BYTES
shadow_turn: .skip 8
shadow_key: .skip 16

.section .rodata
.balign 4
root2: .float 1.41421356
f1_15: .float 1.3225
f4: .float 4
f16: .float 16
f1_25: .float 1.25
f3: .float 3
f10: .float 10
fm10: .float -10
e_two: .float 1.12837917            # 2 / sqrt(pi)
e_a: .float 0.24295
e_b: .float 0.03395
e_c: .float 0.0104
f2_3: .float 2.3
tiny: .float 0.000001

# xmm0 → xmm0: the error function, nearly. Changes xmm1 to xmm3.
leaf erf7
    minss xmm0, [f10]
    maxss xmm0, [fm10]
    mulss xmm0, [e_two]
    movss xmm1, xmm0
    mulss xmm1, xmm0                # xx
    movss xmm2, xmm1
    mulss xmm2, [e_c]
    addss xmm2, [e_b]
    mulss xmm2, xmm1
    addss xmm2, [e_a]
    mulss xmm1, xmm0
    mulss xmm2, xmm1
    addss xmm0, xmm2                # y
    movss xmm1, xmm0
    mulss xmm1, xmm0
    addss xmm1, [one]
    sqrtss xmm1, xmm1
    divss xmm0, xmm1
    ret
# xmm0, xmm1 → xmm0: the first to the power of the second, for a first above 0
leaf powf
    sub rsp, 16
    movss [rsp], xmm1
    movss [rsp+4], xmm0
    fld dword ptr [rsp]
    fld dword ptr [rsp+4]
    fyl2x
    jmp exp2_top
# xmm0 → xmm0: e to the power of it
leaf expf
    sub rsp, 16
    movss [rsp], xmm0
    fld dword ptr [rsp]
    fldl2e
    fmulp
exp2_top:
    fld st(0)
    frndint
    fsub st(1), st
    fxch
    f2xm1
    fld1
    faddp
    fscale
    fstp st(1)
    fstp dword ptr [rsp]
    movss xmm0, [rsp]
    add rsp, 16
    ret

# edi, esi, edx, ecx: a box; xmm0: radius, xmm1: blur (one standard deviation), r8d: colour. What the clip leaves out is not worked out.
fn shadow, 10
    mov [rbp+v0+4], edi
    mov [rbp+v0], esi
    mov [rbp+v1+4], edx
    mov [rbp+v1], ecx
    mov edi, r8d
    movss [rbp+v2+4], xmm0
    movss [rbp+v2], xmm1
    call tint
    mov [rbp+v3], eax
    movss xmm0, [rbp+v2]
    mulss xmm0, [f3]
    cvttss2si ebx, xmm0
    inc ebx                         # how far it reaches
    mov edi, [rbp+v0+4]
    sub edi, ebx
    mov esi, [rbp+v0]
    sub esi, ebx
    mov edx, [rbp+v1+4]
    add edx, ebx
    mov ecx, [rbp+v1]
    add ecx, ebx
    call in_clip
    jno 99f
    # (from a certain size on they all have the same corners)
    movss xmm0, [rbp+v2]
    mulss xmm0, [f16]
    movss xmm1, [rbp+v2+4]
    mulss xmm1, [f4]
    addss xmm0, xmm1
    cvttss2si ecx, xmm0
    add ecx, 64
    mov eax, [rbp+v1+4]
    sub eax, [rbp+v0+4]
    cmp eax, ecx
    cmovg eax, ecx
    mov [shadow_key], eax
    mov eax, [rbp+v1]
    sub eax, [rbp+v0]
    cmp eax, ecx
    cmovg eax, ecx
    mov [shadow_key+4], eax
    mov rax, [rbp+v2]
    mov [shadow_key+8], rax
    call shadow_made
    mov r15, rax
    mov ebx, [r15+SHA_OUT]
    mov r12d, [rbp+v0]
    sub r12d, ebx                   # row
    mov r13d, [rbp+v1]
    add r13d, ebx
    mov [rbp+v4], r12d              # its first
    mov [rbp+v4+4], r13d
    cmp r12d, [clip+4]
    cmovl r12d, [clip+4]
    cmp r13d, [clip+12]
    cmovg r13d, [clip+12]
    # the columns that are wanted
    mov eax, [rbp+v0+4]
    sub eax, ebx
    mov [rbp+v5], eax
    mov ecx, [rbp+v1+4]
    add ecx, ebx
    mov [rbp+v5+4], ecx
    cmp eax, [clip]
    cmovl eax, [clip]
    cmp ecx, [clip+8]
    cmovg ecx, [clip+8]
    sub ecx, eax
    mov [rbp+v6], eax
    mov [rbp+v6+4], ecx
1:  cmp r12d, r13d
    jge 99f
    # the row of the quarter: counted from above or from below, whichever is nearer
    mov eax, r12d
    sub eax, [rbp+v4]
    mov ecx, [rbp+v4+4]
    dec ecx
    sub ecx, r12d
    cmp eax, ecx
    cmovg eax, ecx
    mov ecx, [r15+SHA_ROWS]
    dec ecx
    cmp eax, ecx
    cmovg eax, ecx
    imul eax, [r15+SHA_COLS]
    movsxd r14, eax
    add r14, [r15+SHA_AT]
    # spread over the whole width
    mov esi, [rbp+v6]
    sub esi, [rbp+v5]               # from its left end
    mov edi, [rbp+v5+4]
    dec edi
    sub edi, [rbp+v6]               # from its right end
    mov r8d, [r15+SHA_COLS]
    dec r8d
    xor ecx, ecx
2:  cmp ecx, [rbp+v6+4]
    jge 3f
    mov eax, esi
    cmp eax, edi
    cmovg eax, edi
    cmp eax, r8d
    cmovg eax, r8d
    movzx eax, byte ptr [r14+rax]
    mov [row_cov+rcx], al
    inc esi
    dec edi
    inc ecx
    jmp 2b
3:  mov edi, r12d
    mov esi, [rbp+v6]
    mov edx, [rbp+v6+4]
    mov ecx, [rbp+v3]
    mov r8d, offset row_cov
    call mask_row
    inc r12d
    jmp 1b
99: done

# → rax: the shadow of `shadow_key`, from before or made now
fn shadow_made, 12
    mov ebx, offset shadows
    mov ecx, SHADOWS
    mov rax, [shadow_key]
    mov rdx, [shadow_key+8]
1:  cmp [rbx], rax
    jne 2f
    cmp [rbx+8], rdx
    jne 2f
    mov rax, rbx
    done
2:  add rbx, SHA_BYTES
    dec ecx
    jnz 1b
    # the one made longest ago makes room
    mov rax, [shadow_turn]
    inc qword ptr [shadow_turn]
    and eax, SHADOWS-1
    imul ebx, eax, SHA_BYTES
    add ebx, offset shadows
    cmp qword ptr [rbx+SHA_AT], 0
    je 21f
    mov rdi, [rbx+SHA_AT]
    mov rsi, [rbx+SHA_USED]
    call unmap
21: .set s_s, v0
    .set s_inv, v0+4
    .set s_r0, v1
    .set s_r1, v1+4
    .set s_exp, v2
    .set s_scale, v2+4
    .set s_hw, v3                   # half of its adjusted width and height
    .set s_hh, v3+4
    .set s_min, v4
    .set s_py, v4+4
    .set s_hx, v5
    .set s_hy, v5+4
    .set s_rexp, v6
    mov rax, [shadow_key]
    mov [rbx], rax
    mov rax, [shadow_key+8]
    mov [rbx+8], rax
    movss xmm0, [shadow_key+12]
    # (radius and blur change places in the quadword they came in)
    movss xmm1, [shadow_key+8]
    movss xmm8, xmm1                # blur
    movss xmm9, xmm0                # radius
    movss xmm2, xmm8
    mulss xmm2, [root2]
    maxss xmm2, [tiny]
    movss [rbp+s_s], xmm2
    movss xmm3, [one]
    divss xmm3, xmm2
    movss [rbp+s_inv], xmm3
    cvtsi2ss xmm10, dword ptr [shadow_key]
    cvtsi2ss xmm11, dword ptr [shadow_key+4]
    movss xmm4, xmm10
    minss xmm4, xmm11
    movss [rbp+s_min], xmm4
    mulss xmm4, [half]              # the largest radius there can be
    movss xmm5, xmm9
    mulss xmm5, xmm5
    movss xmm6, xmm2
    mulss xmm6, xmm6
    movss xmm7, xmm6
    mulss xmm7, [f1_15]
    addss xmm7, xmm5
    sqrtss xmm7, xmm7
    minss xmm7, xmm4
    movss [rbp+s_r0], xmm7
    mulss xmm6, [f4]
    addss xmm6, xmm5
    sqrtss xmm6, xmm6
    minss xmm6, xmm4
    movss [rbp+s_r1], xmm6
    addss xmm6, xmm6
    divss xmm6, xmm7
    movss [rbp+s_exp], xmm6
    movss xmm5, [one]
    divss xmm5, xmm6
    movss [rbp+s_rexp], xmm5
    # a long one fades a little more slowly at its short ends
    movss xmm0, xmm10
    mulss xmm0, xmm3
    mulss xmm0, [half]
    mulss xmm0, xmm0
    xorps xmm1, xmm1
    subss xmm1, xmm0
    movss xmm0, xmm1
    call expf
    movss [rbp+s_hx], xmm0
    movss xmm0, xmm11
    mulss xmm0, [rbp+s_inv]
    mulss xmm0, [half]
    mulss xmm0, xmm0
    xorps xmm1, xmm1
    subss xmm1, xmm0
    movss xmm0, xmm1
    call expf
    movss xmm1, [rbp+s_hx]
    subss xmm1, xmm0
    mulss xmm1, [rbp+s_s]
    mulss xmm1, [f1_25]
    xorps xmm2, xmm2
    movss xmm3, xmm1
    minss xmm3, xmm2
    addss xmm10, xmm3
    maxss xmm1, xmm2
    subss xmm11, xmm1
    movss xmm0, xmm10
    maxss xmm0, xmm11
    movss xmm1, xmm9
    mulss xmm1, [half]
    subss xmm0, xmm1
    mulss xmm0, [half]
    mulss xmm0, [rbp+s_inv]
    mulss xmm10, [half]
    movss [rbp+s_hw], xmm10
    mulss xmm11, [half]
    movss [rbp+s_hh], xmm11
    call erf7
    mulss xmm0, [half]
    movss [rbp+s_scale], xmm0
    # its size: beyond that every pixel is like its neighbour
    movss xmm0, xmm8
    mulss xmm0, [f3]
    cvttss2si r12d, xmm0
    inc r12d
    mov [rbx+SHA_OUT], r12d
    movss xmm0, xmm8
    mulss xmm0, [f3]
    addss xmm0, [rbp+s_r1]
    cvttss2si r13d, xmm0
    lea r13d, [r13+r12+2]
    mov eax, [shadow_key]
    lea eax, [rax+r12*2+1]
    shr eax, 1
    cmp eax, r13d
    cmovg eax, r13d
    mov [rbx+SHA_COLS], eax
    mov ecx, [shadow_key+4]
    lea ecx, [rcx+r12*2+1]
    shr ecx, 1
    cmp ecx, r13d
    cmovg ecx, r13d
    mov [rbx+SHA_ROWS], ecx
    imul eax, ecx
    mov [rbx+SHA_USED], rax
    mov edi, eax
    call map_private
    mov [rbx+SHA_AT], rax
    mov r15, rax
    xor r13d, r13d
3:  cmp r13d, [rbx+SHA_ROWS]
    jge 9f
    mov eax, r13d
    sub eax, r12d
    cvtsi2ss xmm0, eax
    addss xmm0, [half]
    cvtsi2ss xmm1, dword ptr [shadow_key+4]
    mulss xmm1, [half]
    subss xmm1, xmm0                # how far from the middle
    subss xmm1, [rbp+s_hh]
    addss xmm1, [rbp+s_r1]
    movss [rbp+s_py], xmm1
    xor r14d, r14d
4:  cmp r14d, [rbx+SHA_COLS]
    jge 8f
    mov eax, r14d
    sub eax, r12d
    cvtsi2ss xmm0, eax
    addss xmm0, [half]
    cvtsi2ss xmm8, dword ptr [shadow_key]
    mulss xmm8, [half]
    subss xmm8, xmm0
    subss xmm8, [rbp+s_hw]
    addss xmm8, [rbp+s_r1]
    movss xmm9, [rbp+s_py]
    xorps xmm10, xmm10
    movss xmm4, xmm8
    maxss xmm4, xmm9
    minss xmm4, xmm10               # inside
    movss xmm5, xmm4
    ucomiss xmm8, xmm10
    jbe 5f
    ucomiss xmm9, xmm10
    jbe 5f
    movss xmm0, xmm8
    movss xmm1, [rbp+s_exp]
    call powf
    movss xmm11, xmm0
    movss xmm0, xmm9
    movss xmm1, [rbp+s_exp]
    call powf
    addss xmm0, xmm11
    movss xmm1, [rbp+s_rexp]
    call powf
    addss xmm5, xmm0
    jmp 6f
5:  maxss xmm8, xmm10
    maxss xmm9, xmm10
    addss xmm5, xmm8
    addss xmm5, xmm9
6:  subss xmm5, [rbp+s_r1]          # its distance
    movss xmm0, xmm5
    addss xmm0, [rbp+s_min]
    mulss xmm0, [rbp+s_inv]
    call erf7
    movss xmm6, xmm0
    movss xmm0, xmm5
    mulss xmm0, [rbp+s_inv]
    call erf7
    subss xmm6, xmm0
    mulss xmm6, [rbp+s_scale]
    mulss xmm6, [f255]
    cvtss2si eax, xmm6
    xor ecx, ecx
    test eax, eax
    cmovs eax, ecx
    mov ecx, 255
    cmp eax, ecx
    cmovg eax, ecx
    mov [r15], al
    inc r15
    inc r14d
    jmp 4b
8:  inc r13d
    jmp 3b
9:  mov rax, rbx
    done

# ---- pictures in another size ----
# rdi: picture, esi, edx: its width and height, ecx, r8d: those it should have, r9: where to. Every new pixel is the mean of those it
# stands for, the nearer the more.
fn resize, 12
    .set z_from, v0
    .set z_sw, v1
    .set z_sh, v1+4
    .set z_dw, v2
    .set z_dh, v2+4
    .set z_to, v3
    .set z_xs, v4                   # for each column: first, how many, and then the weights
    .set z_ys, v5
    .set z_mid, v6
    .set z_heap, v7
    mov [rbp+z_from], rdi
    mov [rbp+z_sw], esi
    mov [rbp+z_sh], edx
    mov [rbp+z_dw], ecx
    mov [rbp+z_dh], r8d
    mov [rbp+z_to], r9
    cmp esi, ecx
    jne 1f
    cmp edx, r8d
    jne 1f
    mov ecx, esi
    imul ecx, edx
    mov rsi, rdi
    mov rdi, r9
    rep movsd
    done
1:  mov edi, [rbp+z_sw]
    mov esi, [rbp+z_dw]
    call weights
    mov [rbp+z_xs], rax
    mov edi, [rbp+z_sh]
    mov esi, [rbp+z_dh]
    call weights
    mov [rbp+z_ys], rax
    # every row in its new width, as four floats a pixel
    mov edi, [rbp+z_dw]
    imul edi, [rbp+z_sh]
    shl rdi, 4
    mov [rbp+z_heap], rdi
    call map_private
    mov [rbp+z_mid], rax
    mov r15, rax
    mov r12, [rbp+z_from]
    mov r13d, [rbp+z_sh]
    pxor xmm7, xmm7
2:  mov rbx, [rbp+z_xs]
    mov r14d, [rbp+z_dw]
3:  mov eax, [rbx]
    mov ecx, [rbx+4]
    add rbx, 8
    lea rsi, [r12+rax*4]
    xorps xmm0, xmm0
4:  movd xmm1, [rsi]
    punpcklbw xmm1, xmm7
    punpcklwd xmm1, xmm7
    cvtdq2ps xmm1, xmm1
    movss xmm2, [rbx]
    shufps xmm2, xmm2, 0
    mulps xmm1, xmm2
    addps xmm0, xmm1
    add rsi, 4
    add rbx, 4
    dec ecx
    jnz 4b
    movups [r15], xmm0
    add r15, 16
    dec r14d
    jnz 3b
    movsxd rax, dword ptr [rbp+z_sw]
    lea r12, [r12+rax*4]
    dec r13d
    jnz 2b
    # and these into their new height
    mov rbx, [rbp+z_ys]
    mov r13d, [rbp+z_dh]
    mov rdi, [rbp+z_to]
    movsxd r14, dword ptr [rbp+z_dw]
    shl r14, 4                      # bytes of a row
5:  movsxd r15, dword ptr [rbx]
    imul r15, r14
    add r15, [rbp+z_mid]
    xor r12d, r12d
6:  lea rsi, [r15+r12]
    mov ecx, [rbx+4]
    lea rdx, [rbx+8]
    xorps xmm0, xmm0
7:  movups xmm1, [rsi]
    movss xmm2, [rdx]
    shufps xmm2, xmm2, 0
    mulps xmm1, xmm2
    addps xmm0, xmm1
    add rsi, r14
    add rdx, 4
    dec ecx
    jnz 7b
    cvtps2dq xmm0, xmm0
    packssdw xmm0, xmm0
    packuswb xmm0, xmm0
    movd [rdi], xmm0
    add rdi, 4
    add r12, 16
    cmp r12, r14
    jb 6b
    mov ecx, [rbx+4]
    lea rbx, [rbx+rcx*4+8]
    dec r13d
    jnz 5b
    mov rdi, [rbp+z_mid]
    mov rsi, [rbp+z_heap]
    call unmap
    done
# edi: from how many, esi: to how many → rax: for each of these which ones it is made of
fn weights, 8
    mov r12d, edi
    mov r13d, esi
    cvtsi2ss xmm8, edi
    cvtsi2ss xmm0, esi
    divss xmm8, xmm0                # how many go into one
    movss xmm9, xmm8
    maxss xmm9, [one]               # how far each reaches
    cvttss2si eax, xmm9
    lea eax, [rax*2+6]
    shl eax, 2
    imul eax, r13d
    mov edi, eax
    call alloc
    mov r15, rax
    mov rbx, rax
    xor r14d, r14d
1:  cvtsi2ss xmm0, r14d
    addss xmm0, [half]
    mulss xmm0, xmm8                # its centre
    movss xmm10, xmm0
    subss xmm0, xmm9
    cvttss2si eax, xmm0             # first
    xor edx, edx
    test eax, eax
    cmovs eax, edx
    movss xmm1, xmm10
    addss xmm1, xmm9
    cvttss2si ecx, xmm1
    inc ecx                         # behind the last
    cmp ecx, r12d
    cmovg ecx, r12d
    lea edx, [rcx-1]
    cmp eax, edx
    cmovg eax, edx
    mov [rbx], eax
    sub ecx, eax
    mov [rbx+4], ecx
    mov esi, ecx
    xorps xmm4, xmm4
    lea rdi, [rbx+8]
2:  cvtsi2ss xmm2, eax
    addss xmm2, [half]
    subss xmm2, xmm10
    movss xmm3, xmm2
    xorps xmm5, xmm5
    subss xmm5, xmm2
    maxss xmm3, xmm5
    divss xmm3, xmm9
    movss xmm5, [one]
    subss xmm5, xmm3
    xorps xmm3, xmm3
    maxss xmm5, xmm3
    movss [rdi], xmm5
    addss xmm4, xmm5
    add rdi, 4
    inc eax
    dec ecx
    jnz 2b
    # together they are one
    xorps xmm3, xmm3
    ucomiss xmm4, xmm3
    ja 3f
    mov dword ptr [rbx+8], 0x3f800000
    movss xmm4, [one]
3:  lea rdi, [rbx+8]
4:  movss xmm5, [rdi]
    divss xmm5, xmm4
    movss [rdi], xmm5
    add rdi, 4
    dec esi
    jnz 4b
    mov rbx, rdi
    inc r14d
    cmp r14d, r13d
    jb 1b
    mov rax, r15
    done
