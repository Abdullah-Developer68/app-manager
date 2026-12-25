# Lines and curves: outlines are cut into short straight pieces, which are then filled or drawn as lines of some width. The path language
# is that of SVG.
.include "macros.inc"

.set SEGMENTS, 200000
.section .bss
.balign 16
.globl segs, seg_count, matrix
segs: .skip SEGMENTS*16             # from x, y to x, y, as floats
seg_count: .skip 8
.balign 16
matrix: .skip 24                    # a, b, c, d, e, f: x' = ax + cy + e, y' = bx + dy + f
.balign 16
p_at: .skip 8                       # where the pen is, in the units of the path
p_begin: .skip 8                    # where this part began
p_ctrl: .skip 8                     # the last control point, for the short curves
.globl p_dev
p_dev: .skip 8                      # where the pen is, in pixels
p_dev0: .skip 8

.section .rodata
.balign 4
f_one: .float 1
f_two: .float 2
f_three: .float 3
f_half: .float 0.5
f_quads: .float 5                   # pieces of a curve: how far it bends, times this, and the root of it
f_cubics: .float 15
f_ten: .float 10
f_tenth: .float 0.1
f_arc: .float 0.4                   # eight times how far off a piece of an arc may be, in pixels
f_max: .float 1e30
.globl f_255
f_255: .float 255
f_tiny: .float 0.0000001
identity: .float 1, 0, 0, 1, 0, 0
.balign 8
deg: .double 0.017453292519943295
two_pi: .double 6.283185307179586

leaf path_begin
    mov qword ptr [seg_count], 0
    movups xmm0, [identity]
    movups [matrix], xmm0
    mov rax, [identity+16]
    mov [matrix+16], rax
    ret
# xmm0, xmm1: x, y in the path → the same in pixels. Changes xmm2 and xmm3.
leaf to_pixels
    movaps xmm2, xmm0
    movaps xmm3, xmm1
    mulss xmm0, [matrix]
    mulss xmm3, [matrix+8]
    addss xmm0, xmm3
    addss xmm0, [matrix+16]
    mulss xmm2, [matrix+4]
    mulss xmm1, [matrix+12]
    addss xmm1, xmm2
    addss xmm1, [matrix+20]
    ret
# xmm0, xmm1: a point in pixels: a straight piece from the pen to there
leaf seg_to
    mov rax, [seg_count]
    cmp rax, SEGMENTS
    jae 1f
    inc qword ptr [seg_count]
    shl rax, 4
    mov rcx, [p_dev]
    mov [segs+rax], rcx
    movss [segs+rax+8], xmm0
    movss [segs+rax+12], xmm1
1:  movss [p_dev], xmm0
    movss [p_dev+4], xmm1
    ret
# xmm0, xmm1: a point of the path. The pen goes there without drawing.
leaf path_move
    movss [p_at], xmm0
    movss [p_at+4], xmm1
    mov rax, [p_at]
    mov [p_begin], rax
    mov [p_ctrl], rax
    call to_pixels
    movss [p_dev], xmm0
    movss [p_dev+4], xmm1
    mov rax, [p_dev]
    mov [p_dev0], rax
    ret
leaf path_line
    movss [p_at], xmm0
    movss [p_at+4], xmm1
    mov rax, [p_at]
    mov [p_ctrl], rax
    call to_pixels
    jmp seg_to
leaf path_close
    mov rax, [p_begin]
    mov [p_at], rax
    mov [p_ctrl], rax
    movss xmm0, [p_dev0]
    movss xmm1, [p_dev0+4]
    jmp seg_to

# The curves below take pixels. xmm0, xmm1: control point, xmm2, xmm3: its end. In between: p(t) = ((p0-2p1+p2)t + 2(p1-p0))t + p0
fn quad_to, 6
    movss xmm4, [p_dev]
    movss xmm5, [p_dev+4]
    movss [rbp+v0], xmm2
    movss [rbp+v0+4], xmm3
    movss xmm6, xmm4                # a = p0 - 2 p1 + p2
    subss xmm6, xmm0
    subss xmm6, xmm0
    addss xmm6, xmm2
    movss xmm7, xmm5
    subss xmm7, xmm1
    subss xmm7, xmm1
    addss xmm7, xmm3
    subss xmm0, xmm4
    addss xmm0, xmm0                # b = 2 (p1 - p0)
    subss xmm1, xmm5
    addss xmm1, xmm1
    movss [rbp+v1], xmm6
    movss [rbp+v1+4], xmm7
    movss [rbp+v2], xmm0
    movss [rbp+v2+4], xmm1
    movss [rbp+v3], xmm4
    movss [rbp+v3+4], xmm5
    mulss xmm6, xmm6
    mulss xmm7, xmm7
    addss xmm6, xmm7
    sqrtss xmm6, xmm6
    mulss xmm6, [f_quads]
    sqrtss xmm6, xmm6
    cvttss2si ebx, xmm6
    inc ebx
    mov eax, 64
    cmp ebx, eax
    cmova ebx, eax
    movss xmm0, [f_one]
    cvtsi2ss xmm1, ebx
    divss xmm0, xmm1
    movss [rbp+v4], xmm0
    mov r12d, 1
1:  cmp r12d, ebx
    jae 2f
    cvtsi2ss xmm4, r12d
    mulss xmm4, [rbp+v4]
    movss xmm0, [rbp+v1]
    mulss xmm0, xmm4
    addss xmm0, [rbp+v2]
    mulss xmm0, xmm4
    addss xmm0, [rbp+v3]
    movss xmm1, [rbp+v1+4]
    mulss xmm1, xmm4
    addss xmm1, [rbp+v2+4]
    mulss xmm1, xmm4
    addss xmm1, [rbp+v3+4]
    call seg_to
    inc r12d
    jmp 1b
2:  movss xmm0, [rbp+v0]
    movss xmm1, [rbp+v0+4]
    call seg_to
    done
# rdi: three points in pixels: two controls and the end
fn cubic_to, 12
    # p(t) = ((d t + c) t + b) t + a, for both coordinates at once
    movq xmm0, [p_dev]
    movq xmm1, [rdi]
    movq xmm2, [rdi+8]
    movq xmm3, [rdi+16]
    movq [rbp+v0], xmm0
    movq [rbp+v5], xmm3
    movss xmm8, [f_three]
    shufps xmm8, xmm8, 0
    # how far it bends: the larger of the two second differences
    movaps xmm4, xmm0
    subps xmm4, xmm1
    subps xmm4, xmm1
    addps xmm4, xmm2
    movaps xmm5, xmm1
    subps xmm5, xmm2
    subps xmm5, xmm2
    addps xmm5, xmm3
    movaps xmm6, xmm4
    mulps xmm6, xmm6
    movaps xmm7, xmm6
    shufps xmm7, xmm7, 0x55
    addss xmm6, xmm7
    movaps xmm9, xmm5
    mulps xmm9, xmm9
    movaps xmm7, xmm9
    shufps xmm7, xmm7, 0x55
    addss xmm9, xmm7
    maxss xmm6, xmm9
    sqrtss xmm6, xmm6
    mulss xmm6, [f_cubics]
    sqrtss xmm6, xmm6
    cvttss2si ebx, xmm6
    inc ebx
    mov eax, 64
    cmp ebx, eax
    cmova ebx, eax
    movaps xmm6, xmm1               # b = 3 (p1 - p0)
    subps xmm6, xmm0
    mulps xmm6, xmm8
    movq [rbp+v1], xmm6
    mulps xmm4, xmm8                # c = 3 (p0 - 2 p1 + p2)
    movq [rbp+v2], xmm4
    movaps xmm7, xmm1               # d = p3 - p0 + 3 (p1 - p2)
    subps xmm7, xmm2
    mulps xmm7, xmm8
    addps xmm7, xmm3
    subps xmm7, xmm0
    movq [rbp+v3], xmm7
    movss xmm0, [f_one]
    cvtsi2ss xmm1, ebx
    divss xmm0, xmm1
    movss [rbp+v4], xmm0
    mov r12d, 1
1:  cmp r12d, ebx
    jae 2f
    cvtsi2ss xmm4, r12d
    mulss xmm4, [rbp+v4]
    shufps xmm4, xmm4, 0
    movq xmm0, [rbp+v3]
    mulps xmm0, xmm4
    movq xmm5, [rbp+v2]
    addps xmm0, xmm5
    mulps xmm0, xmm4
    movq xmm5, [rbp+v1]
    addps xmm0, xmm5
    mulps xmm0, xmm4
    movq xmm5, [rbp+v0]
    addps xmm0, xmm5
    movaps xmm1, xmm0
    shufps xmm1, xmm1, 0x55
    call seg_to
    inc r12d
    jmp 1b
2:  movss xmm0, [rbp+v5]
    movss xmm1, [rbp+v5+4]
    call seg_to
    done

# rdi: six floats: an arc as SVG has it: both radii, how far they are turned (degrees), whether it is the large one, whether it turns
# clockwise, and rsi: where it ends (x, y). All in the units of the path.
fn path_arc, 22
    .set a_rx, v0
    .set a_ry, v1
    .set a_cos, v2
    .set a_sin, v3
    .set a_x1, v4                   # half the way from the end to the start, turned
    .set a_y1, v5
    .set a_cx, v6
    .set a_cy, v7
    .set a_from, v8                 # angles
    .set a_sweep, v9
    .set a_step, v10
    .set a_tmp, v11
    .set a_ex, v12
    .set a_ey, v13
    .set a_mx, v14
    .set a_my, v15
    mov r12, rdi
    mov r13, rsi
    # (x87: the angles need it anyway)
    fld dword ptr [r12]
    fabs
    fstp qword ptr [rbp+a_rx]
    fld dword ptr [r12+4]
    fabs
    fstp qword ptr [rbp+a_ry]
    fld dword ptr [r13]
    fstp qword ptr [rbp+a_ex]
    fld dword ptr [r13+4]
    fstp qword ptr [rbp+a_ey]
    xorpd xmm0, xmm0
    ucomisd xmm0, [rbp+a_rx]
    je 90f
    ucomisd xmm0, [rbp+a_ry]
    je 90f
    mov rax, [r13]
    cmp rax, [p_at]
    je 99f
    fld dword ptr [r12+8]
    fmul qword ptr [deg]
    fsincos
    fstp qword ptr [rbp+a_cos]
    fstp qword ptr [rbp+a_sin]
    cvtss2sd xmm0, dword ptr [p_at]
    cvtss2sd xmm1, dword ptr [p_at+4]
    movsd xmm2, [rbp+a_ex]
    movsd xmm3, [rbp+a_ey]
    movsd xmm8, [d_half]
    movsd xmm4, xmm0
    addsd xmm4, xmm2
    mulsd xmm4, xmm8
    movsd [rbp+a_mx], xmm4          # the middle
    movsd xmm5, xmm1
    addsd xmm5, xmm3
    mulsd xmm5, xmm8
    movsd [rbp+a_my], xmm5
    subsd xmm0, xmm2
    mulsd xmm0, xmm8
    subsd xmm1, xmm3
    mulsd xmm1, xmm8
    movsd xmm6, [rbp+a_cos]
    movsd xmm7, [rbp+a_sin]
    movsd xmm2, xmm0
    mulsd xmm2, xmm6
    movsd xmm3, xmm1
    mulsd xmm3, xmm7
    addsd xmm2, xmm3                # x1'
    mulsd xmm1, xmm6
    mulsd xmm0, xmm7
    subsd xmm1, xmm0                # y1'
    movsd [rbp+a_x1], xmm2
    movsd [rbp+a_y1], xmm1
    # radii that are too short to reach grow
    movsd xmm3, xmm2
    divsd xmm3, [rbp+a_rx]
    mulsd xmm3, xmm3
    movsd xmm4, xmm1
    divsd xmm4, [rbp+a_ry]
    mulsd xmm4, xmm4
    addsd xmm3, xmm4
    movsd xmm5, [d_one]
    ucomisd xmm3, xmm5
    jbe 1f
    sqrtsd xmm3, xmm3
    movsd xmm4, xmm3
    mulsd xmm3, [rbp+a_rx]
    movsd [rbp+a_rx], xmm3
    mulsd xmm4, [rbp+a_ry]
    movsd [rbp+a_ry], xmm4
1:  # the centre
    movsd xmm8, [rbp+a_rx]
    mulsd xmm8, xmm8                # rx2
    movsd xmm9, [rbp+a_ry]
    mulsd xmm9, xmm9                # ry2
    movsd xmm10, xmm2
    mulsd xmm10, xmm10              # x2
    movsd xmm11, xmm1
    mulsd xmm11, xmm11              # y2
    movsd xmm3, xmm8
    mulsd xmm3, xmm11
    movsd xmm4, xmm9
    mulsd xmm4, xmm10
    addsd xmm3, xmm4                # rx2 y2 + ry2 x2
    movsd xmm4, xmm8
    mulsd xmm4, xmm9
    subsd xmm4, xmm3
    xorpd xmm5, xmm5
    maxsd xmm4, xmm5
    divsd xmm4, xmm3
    sqrtsd xmm4, xmm4
    # (the sign: minus when both flags are the same)
    movss xmm5, [r12+12]
    ucomiss xmm5, [r12+16]
    jne 2f
    xorpd xmm5, xmm5
    subsd xmm5, xmm4
    movsd xmm4, xmm5
2:  movsd xmm5, xmm4
    mulsd xmm5, [rbp+a_rx]
    mulsd xmm5, xmm1
    divsd xmm5, [rbp+a_ry]          # cx'
    mulsd xmm4, [rbp+a_ry]
    mulsd xmm4, xmm2
    divsd xmm4, [rbp+a_rx]
    xorpd xmm3, xmm3
    subsd xmm3, xmm4                # cy'
    # the angles of both ends
    movsd xmm0, xmm2
    subsd xmm0, xmm5
    divsd xmm0, [rbp+a_rx]
    movsd [rbp+a_tmp], xmm1
    subsd xmm1, xmm3
    divsd xmm1, [rbp+a_ry]
    movsd [rbp+a_cx], xmm5
    movsd [rbp+a_cy], xmm3
    sub rsp, 16
    movsd [rsp], xmm1
    movsd [rsp+8], xmm0
    fld qword ptr [rsp]
    fld qword ptr [rsp+8]
    fpatan
    fstp qword ptr [rbp+a_from]
    xorpd xmm0, xmm0
    subsd xmm0, [rbp+a_x1]
    subsd xmm0, [rbp+a_cx]
    divsd xmm0, [rbp+a_rx]
    xorpd xmm1, xmm1
    subsd xmm1, [rbp+a_y1]
    subsd xmm1, [rbp+a_cy]
    divsd xmm1, [rbp+a_ry]
    movsd [rsp], xmm1
    movsd [rsp+8], xmm0
    fld qword ptr [rsp]
    fld qword ptr [rsp+8]
    fpatan
    fsub qword ptr [rbp+a_from]
    fstp qword ptr [rbp+a_sweep]
    add rsp, 16
    # from one to the other, the way that was asked for
    xorpd xmm0, xmm0
    movsd xmm1, [rbp+a_sweep]
    movss xmm2, [r12+16]
    xorps xmm3, xmm3
    ucomiss xmm2, xmm3
    je 3f
    ucomisd xmm1, xmm0
    jae 4f
    addsd xmm1, [two_pi]
    jmp 4f
3:  ucomisd xmm1, xmm0
    jbe 4f
    subsd xmm1, [two_pi]
4:  movsd [rbp+a_sweep], xmm1
    # back from the turned units
    movsd xmm0, [rbp+a_cx]
    movsd xmm1, [rbp+a_cy]
    movsd xmm2, xmm0
    mulsd xmm2, [rbp+a_cos]
    movsd xmm3, xmm1
    mulsd xmm3, [rbp+a_sin]
    subsd xmm2, xmm3
    addsd xmm2, [rbp+a_mx]
    mulsd xmm0, [rbp+a_sin]
    mulsd xmm1, [rbp+a_cos]
    addsd xmm0, xmm1
    addsd xmm0, [rbp+a_my]
    movsd [rbp+a_cx], xmm2
    movsd [rbp+a_cy], xmm0
    # pieces: as many as it takes for the larger radius in pixels
    movsd xmm0, [rbp+a_rx]
    maxsd xmm0, [rbp+a_ry]
    cvtsd2ss xmm0, xmm0
    call pixels_of
    maxss xmm0, [f_tenth]
    movss xmm1, [f_arc]
    divss xmm1, xmm0
    sqrtss xmm1, xmm1               # the angle of one
    cvtss2sd xmm1, xmm1
    movsd xmm2, [rbp+a_sweep]
    xorpd xmm3, xmm3
    subsd xmm3, xmm2
    maxsd xmm3, xmm2
    divsd xmm3, xmm1
    cvttsd2si ebx, xmm3
    inc ebx
    mov eax, 256
    cmp ebx, eax
    cmova ebx, eax
    cvtsi2sd xmm4, ebx
    divsd xmm2, xmm4
    movsd [rbp+a_step], xmm2
    mov r14d, 1
5:  cmp r14d, ebx
    jae 90f
    cvtsi2sd xmm0, r14d
    mulsd xmm0, [rbp+a_step]
    addsd xmm0, [rbp+a_from]
    movsd [rbp+a_tmp], xmm0
    fld qword ptr [rbp+a_tmp]
    fsincos
    fmul qword ptr [rbp+a_rx]
    fstp qword ptr [rbp+a_x1]
    fmul qword ptr [rbp+a_ry]
    fstp qword ptr [rbp+a_y1]
    movsd xmm0, [rbp+a_x1]
    movsd xmm1, [rbp+a_y1]
    movsd xmm2, xmm0
    mulsd xmm2, [rbp+a_cos]
    movsd xmm3, xmm1
    mulsd xmm3, [rbp+a_sin]
    subsd xmm2, xmm3
    addsd xmm2, [rbp+a_cx]
    mulsd xmm0, [rbp+a_sin]
    mulsd xmm1, [rbp+a_cos]
    addsd xmm1, xmm0
    addsd xmm1, [rbp+a_cy]
    cvtsd2ss xmm0, xmm2
    cvtsd2ss xmm1, xmm1
    call to_pixels
    call seg_to
    inc r14d
    jmp 5b
90: movss xmm0, [r13]
    movss xmm1, [r13+4]
    call path_line
99: done
.section .rodata
.balign 8
d_half: .double 0.5
d_one: .double 1
.globl d_one, d_half

# xmm0: a length in the path → xmm0: about how many pixels that is
leaf pixels_of
    movss xmm1, [matrix]
    mulss xmm1, [matrix+12]
    movss xmm2, [matrix+4]
    mulss xmm2, [matrix+8]
    subss xmm1, xmm2
    xorps xmm2, xmm2
    subss xmm2, xmm1
    maxss xmm1, xmm2
    sqrtss xmm1, xmm1
    mulss xmm0, xmm1
    ret

# ---- shapes ----
# rdi: x, y, width, height, and both radii of its corners, as floats
fn path_rect, 10
    mov r12, rdi
    movss xmm0, [r12+8]
    movss xmm1, [r12+12]
    addss xmm0, [r12]
    addss xmm1, [r12+4]
    movss [rbp+v0], xmm0            # right
    movss [rbp+v0+4], xmm1          # bottom
    # its corners take no more than half of a side
    movss xmm2, [r12+8]
    mulss xmm2, [f_half]
    minss xmm2, [r12+16]
    movss xmm3, [r12+12]
    mulss xmm3, [f_half]
    minss xmm3, [r12+20]
    # (an arc: both radii, not turned, the small one, clockwise)
    movss [rbp+v5], xmm2
    movss [rbp+v5+4], xmm3
    mov dword ptr [rbp+v4], 0
    mov dword ptr [rbp+v4+4], 0
    mov dword ptr [rbp+v3], 0x3f800000
    movss xmm0, [r12]
    addss xmm0, xmm2
    movss xmm1, [r12+4]
    call path_move
    movss xmm0, [rbp+v0]
    subss xmm0, [rbp+v5]
    movss xmm1, [r12+4]
    call path_line
    movss xmm0, [rbp+v0]
    movss xmm1, [r12+4]
    addss xmm1, [rbp+v5+4]
    call 5f
    movss xmm0, [rbp+v0]
    movss xmm1, [rbp+v0+4]
    subss xmm1, [rbp+v5+4]
    call path_line
    movss xmm0, [rbp+v0]
    subss xmm0, [rbp+v5]
    movss xmm1, [rbp+v0+4]
    call 5f
    movss xmm0, [r12]
    addss xmm0, [rbp+v5]
    movss xmm1, [rbp+v0+4]
    call path_line
    movss xmm0, [r12]
    movss xmm1, [rbp+v0+4]
    subss xmm1, [rbp+v5+4]
    call 5f
    movss xmm0, [r12]
    movss xmm1, [r12+4]
    addss xmm1, [rbp+v5+4]
    call path_line
    movss xmm0, [r12]
    addss xmm0, [rbp+v5]
    movss xmm1, [r12+4]
    call 5f
    call path_close
    done
5:  # around a corner to xmm0, xmm1
    movss [rbp+v1], xmm0
    movss [rbp+v1+4], xmm1
    lea rdi, [rbp+v5]
    lea rsi, [rbp+v1]
    sub rsp, 8
    call path_arc
    add rsp, 8
    ret
# rdi: centre and both radii
fn path_ellipse, 8
    mov r12, rdi
    movss xmm0, [r12+8]
    movss xmm1, [r12+12]
    movss [rbp+v3], xmm0
    movss [rbp+v3+4], xmm1
    mov qword ptr [rbp+v2], 0
    mov dword ptr [rbp+v1], 0x3f800000
    movss xmm0, [r12]
    subss xmm0, [r12+8]
    movss xmm1, [r12+4]
    call path_move
    movss xmm0, [r12]
    addss xmm0, [r12+8]
    movss xmm1, [r12+4]
    movss [rbp+v4], xmm0
    movss [rbp+v4+4], xmm1
    lea rdi, [rbp+v3]
    lea rsi, [rbp+v4]
    call path_arc
    movss xmm0, [r12]
    subss xmm0, [r12+8]
    movss [rbp+v4], xmm0
    lea rdi, [rbp+v3]
    lea rsi, [rbp+v4]
    call path_arc
    call path_close
    done

# rdi: a cursor (place, end): the next number → yes and xmm0. Commas and spaces before it are skipped.
leaf next_number
    mov rsi, [rdi]
    mov rdx, [rdi+8]
1:  cmp rsi, rdx
    jae 9f
    movzx eax, byte ptr [rsi]
    cmp al, ','
    je 2f
    cmp al, 32
    ja 3f
2:  inc rsi
    jmp 1b
3:  xorpd xmm0, xmm0
    movsd xmm2, [d_ten]
    xor r8d, r8d                    # minus
    xor r9d, r9d                    # digits
    cmp al, '-'
    jne 31f
    inc r8d
    inc rsi
    jmp 4f
31: cmp al, '+'
    jne 4f
    inc rsi
4:  cmp rsi, rdx
    jae 7f
    movzx eax, byte ptr [rsi]
    sub eax, '0'
    cmp eax, 9
    ja 5f
    mulsd xmm0, xmm2
    cvtsi2sd xmm1, eax
    addsd xmm0, xmm1
    inc rsi
    inc r9d
    jmp 4b
5:  cmp eax, '.'-'0'
    jne 7f
    inc rsi
    movsd xmm3, [d_one]
6:  cmp rsi, rdx
    jae 61f
    movzx eax, byte ptr [rsi]
    sub eax, '0'
    cmp eax, 9
    ja 61f
    mulsd xmm0, xmm2
    mulsd xmm3, xmm2
    cvtsi2sd xmm1, eax
    addsd xmm0, xmm1
    inc rsi
    inc r9d
    jmp 6b
61: divsd xmm0, xmm3
7:  test r9d, r9d
    jz 9f
    # an exponent (`em` and `ex` are none)
    lea rax, [rsi+1]
    cmp rax, rdx
    jae 8f
    mov al, [rsi]
    or al, 32
    cmp al, 'e'
    jne 8f
    movzx eax, byte ptr [rsi+1]
    xor r10d, r10d
    lea r11, [rsi+1]
    cmp al, '-'
    jne 71f
    inc r10d
    inc r11
    jmp 72f
71: cmp al, '+'
    jne 72f
    inc r11
72: xor ecx, ecx
    xor r9d, r9d
73: cmp r11, rdx
    jae 74f
    movzx eax, byte ptr [r11]
    sub eax, '0'
    cmp eax, 9
    ja 74f
    imul ecx, ecx, 10
    add ecx, eax
    inc r9d
    inc r11
    jmp 73b
74: test r9d, r9d
    jz 8f
    mov rsi, r11
    cmp ecx, 40
    jbe 75f
    mov ecx, 40
75: test ecx, ecx
    jz 8f
    test r10d, r10d
    jnz 76f
    mulsd xmm0, xmm2
    jmp 77f
76: divsd xmm0, xmm2
77: dec ecx
    jmp 75b
8:  test r8d, r8d
    jz 81f
    xorpd xmm1, xmm1
    subsd xmm1, xmm0
    movsd xmm0, xmm1
81: cvtsd2ss xmm0, xmm0
    mov [rdi], rsi
    mov eax, 1
    test eax, eax
    ret
9:  mov [rdi], rsi
    xor eax, eax
    ret
.section .rodata
.balign 8
d_ten: .double 10

# rdi, rsi: the `d` of an SVG path
fn path_svg, 14
    .set d_cur, v1                  # place, end
    .set d_cmd, v2
    .set d_n, v9                    # up to seven numbers
    lea rax, [rdi+rsi]
    mov [rbp+d_cur], rdi
    mov [rbp+d_cur+8], rax
    mov qword ptr [rbp+d_cmd], 0
    xor r14d, r14d                  # the command before: a curve whose control point counts?
1:  # a letter, or more numbers for the last one
    mov rsi, [rbp+d_cur]
2:  cmp rsi, [rbp+d_cur+8]
    jae 99f
    movzx eax, byte ptr [rsi]
    cmp al, 32
    jbe 21f
    cmp al, ','
    jne 22f
21: inc rsi
    jmp 2b
22: mov ecx, eax
    or ecx, 32
    sub ecx, 'a'
    cmp ecx, 25
    ja 3f
    inc rsi
    mov [rbp+d_cmd], rax
    mov [rbp+d_cur], rsi
    or al, 32
    cmp al, 'z'
    jne 3f
    call path_close
    xor r14d, r14d
    mov qword ptr [rbp+d_cmd], 0
    jmp 1b
3:  mov rbx, [rbp+d_cmd]
    test ebx, ebx
    jz 99f
    mov r12d, ebx
    or r12d, 32                     # which
    # its numbers
    mov ecx, 2
    cmp r12d, 'h'
    je 31f
    cmp r12d, 'v'
    jne 32f
31: mov ecx, 1
32: cmp r12d, 's'
    je 33f
    cmp r12d, 'q'
    jne 34f
33: mov ecx, 4
34: cmp r12d, 'c'
    jne 35f
    mov ecx, 6
35: cmp r12d, 'a'
    jne 36f
    mov ecx, 7
36: mov r13d, ecx
    xor r15d, r15d
4:  cmp r15d, r13d
    jae 5f
    cmp r12d, 'a'
    jne 42f
    lea eax, [r15-3]
    cmp eax, 1
    ja 42f
    # a flag is one digit, and the next number may follow at once
    mov rsi, [rbp+d_cur]
41: cmp rsi, [rbp+d_cur+8]
    jae 99f
    movzx eax, byte ptr [rsi]
    inc rsi
    cmp al, 32
    jbe 41b
    cmp al, ','
    je 41b
    mov [rbp+d_cur], rsi
    sub eax, '0'
    cmp eax, 1
    ja 99f
    cvtsi2ss xmm0, eax
    jmp 43f
42: lea rdi, [rbp+d_cur]
    call next_number
    jno 99f
43: movss [rbp+r15*4+d_n], xmm0
    inc r15d
    jmp 4b
5:  # small letters count from where the pen is
    cmp ebx, r12d
    jne 6f
    movss xmm4, [p_at]
    movss xmm5, [p_at+4]
    cmp r12d, 'h'
    je 51f
    cmp r12d, 'v'
    je 52f
    xor ecx, ecx
    cmp r12d, 'a'
    jne 50f
    mov ecx, 5
50: movss xmm0, [rbp+rcx*4+d_n]
    addss xmm0, xmm4
    movss [rbp+rcx*4+d_n], xmm0
    movss xmm0, [rbp+rcx*4+d_n+4]
    addss xmm0, xmm5
    movss [rbp+rcx*4+d_n+4], xmm0
    add ecx, 2
    cmp ecx, r13d
    jb 50b
    jmp 6f
51: movss xmm0, [rbp+d_n]
    addss xmm0, xmm4
    movss [rbp+d_n], xmm0
    jmp 6f
52: movss xmm0, [rbp+d_n]
    addss xmm0, xmm5
    movss [rbp+d_n], xmm0
6:  movss xmm0, [rbp+d_n]
    movss xmm1, [rbp+d_n+4]
    cmp r12d, 'm'
    je 61f
    cmp r12d, 'l'
    je 62f
    cmp r12d, 'h'
    je 63f
    cmp r12d, 'v'
    je 64f
    cmp r12d, 'c'
    je 65f
    cmp r12d, 's'
    je 66f
    cmp r12d, 'q'
    je 67f
    cmp r12d, 't'
    je 68f
    cmp r12d, 'a'
    jne 99f
    lea rdi, [rbp+d_n]
    lea rsi, [rbp+d_n+20]
    call path_arc
    mov rax, [rbp+d_n+20]
    mov [p_at], rax
    mov [p_ctrl], rax
    xor r14d, r14d
    jmp 1b
61: call path_move
    sub dword ptr [rbp+d_cmd], 1    # what follows are lines: `l` comes before `m`
    xor r14d, r14d
    jmp 1b
63: movss xmm1, [p_at+4]
62: call path_line
    xor r14d, r14d
    jmp 1b
64: movss xmm1, xmm0
    movss xmm0, [p_at]
    jmp 62b
66: # the control point of the curve before, seen from the other side
    mov rax, [rbp+d_n+8]
    mov [rbp+d_n+16], rax
    mov rax, [rbp+d_n]
    mov [rbp+d_n+8], rax
    cmp r14d, 1
    call 8f
    movss [rbp+d_n], xmm0
    movss [rbp+d_n+4], xmm1
65: mov rax, [rbp+d_n+8]
    mov [p_ctrl], rax
    xor r15d, r15d
651: movss xmm0, [rbp+r15*8+d_n]
    movss xmm1, [rbp+r15*8+d_n+4]
    call to_pixels
    movss [rbp+r15*8+v13], xmm0
    movss [rbp+r15*8+v13+4], xmm1
    inc r15d
    cmp r15d, 3
    jb 651b
    lea rdi, [rbp+v13]
    call cubic_to
    mov rax, [rbp+d_n+16]
    mov [p_at], rax
    mov r14d, 1
    jmp 1b
68: mov rax, [rbp+d_n]
    mov [rbp+d_n+8], rax
    cmp r14d, 2
    call 8f
    movss [rbp+d_n], xmm0
    movss [rbp+d_n+4], xmm1
67: mov rax, [rbp+d_n]
    mov [p_ctrl], rax
    movss xmm0, [rbp+d_n+8]
    movss xmm1, [rbp+d_n+12]
    call to_pixels
    movss [rbp+v13], xmm0
    movss [rbp+v13+4], xmm1
    movss xmm0, [rbp+d_n]
    movss xmm1, [rbp+d_n+4]
    call to_pixels
    movss xmm2, [rbp+v13]
    movss xmm3, [rbp+v13+4]
    call quad_to
    mov rax, [rbp+d_n+8]
    mov [p_at], rax
    mov r14d, 2
    jmp 1b
8:  # equal: the last control point counts
    movss xmm0, [p_at]
    movss xmm1, [p_at+4]
    jne 81f
    addss xmm0, xmm0
    subss xmm0, [p_ctrl]
    addss xmm1, xmm1
    subss xmm1, [p_ctrl+4]
81: ret
99: done

# ---- from pieces to a mask ----
# rdi: where to (a byte a pixel), esi, edx: width and height, xmm0: half the width of the line, round at its ends and corners
fn stroke_mask, 8
    mov r12, rdi
    mov r13d, esi
    mov r14d, edx
    movss [rbp+v0], xmm0
    lea eax, [r13+3]
    and eax, -4
    mov [rbp+v1], eax               # pixels of a row here
    imul eax, r14d
    mov [rbp+v1+4], eax
    mov edi, eax
    shl rdi, 2
    mov [rbp+v2], rdi
    call mask_room
    mov r15, rax                    # for each pixel, how far the nearest line is, squared
    mov rdi, rax
    mov ecx, [rbp+v1+4]
    mov eax, 0x7149f2ca             # 1e30
    rep stosd
    movss xmm12, [rbp+v0]
    addss xmm12, [f_one]            # how far from a line anything can be seen
    mov ebx, offset segs
    mov r11, [seg_count]
    shl r11, 4
    add r11, rbx
1:  cmp rbx, r11
    jae 5f
    movss xmm0, [rbx]
    movss xmm1, [rbx+4]
    movss xmm2, [rbx+8]
    movss xmm3, [rbx+12]
    # its rows
    movss xmm4, xmm1
    minss xmm4, xmm3
    subss xmm4, xmm12
    cvttss2si r8d, xmm4
    xor eax, eax
    test r8d, r8d
    cmovs r8d, eax
    movss xmm4, xmm1
    maxss xmm4, xmm3
    addss xmm4, xmm12
    cvttss2si r9d, xmm4
    inc r9d
    cmp r9d, r14d
    cmovg r9d, r14d
    # its columns, in fours
    movss xmm4, xmm0
    minss xmm4, xmm2
    subss xmm4, xmm12
    cvttss2si r10d, xmm4
    test r10d, r10d
    cmovs r10d, eax
    and r10d, -4
    movss xmm4, xmm0
    maxss xmm4, xmm2
    addss xmm4, xmm12
    cvttss2si esi, xmm4
    inc esi
    cmp esi, r13d
    cmovg esi, r13d
    subss xmm2, xmm0                # where it goes
    subss xmm3, xmm1
    movss xmm5, xmm2
    mulss xmm5, xmm5
    movss xmm6, xmm3
    mulss xmm6, xmm6
    addss xmm5, xmm6
    addss xmm5, [f_tiny]
    movss xmm6, [f_one]
    divss xmm6, xmm5
    shufps xmm0, xmm0, 0
    shufps xmm2, xmm2, 0
    shufps xmm3, xmm3, 0
    shufps xmm6, xmm6, 0
    movaps xmm11, [f_ones]
2:  cmp r8d, r9d
    jge 4f
    cvtsi2ss xmm7, r8d
    addss xmm7, [f_half]
    subss xmm7, xmm1
    shufps xmm7, xmm7, 0            # y from its start
    mov ecx, r10d
    mov eax, r8d
    imul eax, [rbp+v1]
    add eax, r10d
    movsxd rax, eax
    lea rdi, [r15+rax*4]
3:  cmp ecx, esi
    jge 31f
    cvtsi2ss xmm8, ecx
    shufps xmm8, xmm8, 0
    addps xmm8, [f_steps]
    subps xmm8, xmm0                # x from its start
    movaps xmm9, xmm8
    mulps xmm9, xmm2
    movaps xmm10, xmm7
    mulps xmm10, xmm3
    addps xmm9, xmm10
    mulps xmm9, xmm6
    xorps xmm10, xmm10
    maxps xmm9, xmm10
    minps xmm9, xmm11               # how far along the nearest point of it is
    movaps xmm10, xmm9
    mulps xmm10, xmm2
    subps xmm8, xmm10
    mulps xmm8, xmm8
    mulps xmm9, xmm3
    movaps xmm10, xmm7
    subps xmm10, xmm9
    mulps xmm10, xmm10
    addps xmm8, xmm10
    movups xmm9, [rdi]
    minps xmm8, xmm9
    movups [rdi], xmm8
    add rdi, 16
    add ecx, 4
    jmp 3b
31: inc r8d
    jmp 2b
4:  add rbx, 16
    jmp 1b
5:  movss xmm1, [rbp+v0]
    addss xmm1, [f_half]
    movss xmm3, [rbp+v0]            # a line narrower than a pixel never covers one
    addss xmm3, xmm3
    minss xmm3, [f_one]
    xor ebx, ebx
6:  cmp ebx, r14d
    jge 9f
    xor ecx, ecx
7:  cmp ecx, r13d
    jge 8f
    sqrtss xmm0, [r15+rcx*4]
    movss xmm2, xmm1
    subss xmm2, xmm0
    xorps xmm0, xmm0
    maxss xmm2, xmm0
    minss xmm2, xmm3
    mulss xmm2, [f_255]
    cvtss2si eax, xmm2
    mov [r12], al
    inc r12
    inc ecx
    jmp 7b
8:  mov eax, [rbp+v1]
    lea r15, [r15+rax*4]
    inc ebx
    jmp 6b
9:  done
.section .rodata
.balign 16
f_ones: .float 1, 1, 1, 1
f_steps: .float 0.5, 1.5, 2.5, 3.5

# rdi: bytes → rax: room to work in, until somebody else asks
.section .bss
.balign 8
room: .skip 8
room_size: .skip 8
fn mask_room
    cmp rdi, [room_size]
    jbe 2f
    mov rbx, rdi
    cmp qword ptr [room_size], 0
    je 1f
    mov rdi, [room]
    mov rsi, [room_size]
    call unmap
1:  lea rdi, [rbx+rbx+65536]
    mov [room_size], rdi
    call map_private
    mov [room], rax
2:  mov rax, [room]
    done

# rdi: where to (a byte a pixel), esi, edx: width and height, ecx: 1 to leave out what is inside twice (even-odd)
fn fill_mask, 6
    mov r12, rdi
    mov r13d, esi
    mov r14d, edx
    mov [rbp+v0], ecx
    lea eax, [r13+2]
    mov [rbp+v1], eax
    imul eax, r14d
    mov [rbp+v1+4], eax
    mov edi, eax
    shl rdi, 2
    call mask_room
    mov r15, rax
    mov rdi, rax
    mov ecx, [rbp+v1+4]
    xor eax, eax
    rep stosd
    cvtsi2ss xmm14, r13d            # width
    mov ebx, offset segs
    mov r11, [seg_count]
    shl r11, 4
    add r11, rbx
1:  cmp rbx, r11
    jae 7f
    movss xmm0, [rbx]
    movss xmm1, [rbx+4]
    movss xmm2, [rbx+8]
    movss xmm3, [rbx+12]
    movss xmm4, [f_one]             # its direction
    ucomiss xmm1, xmm3
    je 6f
    jb 2f
    movss xmm5, xmm0
    movss xmm0, xmm2
    movss xmm2, xmm5
    movss xmm5, xmm1
    movss xmm1, xmm3
    movss xmm3, xmm5
    xorps xmm5, xmm5
    subss xmm5, xmm4
    movss xmm4, xmm5
2:  # downwards from xmm0, xmm1 to xmm2, xmm3
    subss xmm2, xmm0
    movss xmm5, xmm3
    subss xmm5, xmm1
    divss xmm2, xmm5                # x for each row
    xorps xmm15, xmm15
    ucomiss xmm1, xmm15
    jae 21f
    movss xmm5, xmm1
    mulss xmm5, xmm2
    subss xmm0, xmm5
    movss xmm1, xmm15
21: ucomiss xmm3, xmm15
    jbe 6f
    cvttss2si r8d, xmm1             # row
3:  cmp r8d, r14d
    jge 6f
    cvtsi2ss xmm6, r8d
    ucomiss xmm6, xmm3
    jae 6f
    movss xmm7, xmm6
    addss xmm7, [f_one]
    minss xmm7, xmm3
    maxss xmm6, xmm1
    subss xmm7, xmm6                # how much of the row it crosses
    movss xmm8, xmm2
    mulss xmm8, xmm7
    addss xmm8, xmm0                # x at its lower end
    mulss xmm7, xmm4                # with its direction
    movss xmm9, xmm0
    movss xmm10, xmm8
    movss xmm0, xmm8
    # (what is left of the mask counts at its left edge)
    maxss xmm9, xmm15
    minss xmm9, xmm14
    maxss xmm10, xmm15
    minss xmm10, xmm14
    movss xmm11, xmm9
    minss xmm9, xmm10               # from the left
    maxss xmm10, xmm11              # to the right
    cvttss2si ecx, xmm9
    cvtsi2ss xmm11, ecx             # floor of the left end
    mov eax, r8d
    imul eax, [rbp+v1]
    add eax, ecx
    movsxd rax, eax
    lea rdi, [r15+rax*4]
    cvttss2si edx, xmm10
    cvtsi2ss xmm12, edx
    ucomiss xmm12, xmm10
    jae 31f
    inc edx                         # ceiling of the right end
31: lea eax, [rcx+1]
    cmp edx, eax
    jg 4f
    # within one pixel
    movss xmm12, xmm9
    addss xmm12, xmm10
    mulss xmm12, [f_half]
    subss xmm12, xmm11
    mulss xmm12, xmm7
    movss xmm13, xmm7
    subss xmm13, xmm12
    addss xmm13, [rdi]
    movss [rdi], xmm13
    addss xmm12, [rdi+4]
    movss [rdi+4], xmm12
    jmp 5f
4:  # over several
    movss xmm12, xmm10
    subss xmm12, xmm9
    movss xmm13, [f_one]
    divss xmm13, xmm12              # s
    subss xmm9, xmm11               # x0f
    movss xmm12, [f_one]
    subss xmm12, xmm9
    mulss xmm12, xmm12
    mulss xmm12, xmm13
    mulss xmm12, [f_half]           # a0
    cvtsi2ss xmm11, edx
    subss xmm10, xmm11
    addss xmm10, [f_one]            # x1f
    mulss xmm10, xmm10
    mulss xmm10, xmm13
    mulss xmm10, [f_half]           # am
    movss xmm11, xmm12
    mulss xmm11, xmm7
    addss xmm11, [rdi]
    movss [rdi], xmm11
    sub edx, ecx                    # columns
    cmp edx, 2
    jne 41f
    movss xmm11, [f_one]
    subss xmm11, xmm12
    subss xmm11, xmm10
    mulss xmm11, xmm7
    addss xmm11, [rdi+4]
    movss [rdi+4], xmm11
    jmp 43f
41: movss xmm11, [f_onehalf]
    subss xmm11, xmm9
    mulss xmm11, xmm13              # a1
    movss xmm9, xmm11
    subss xmm9, xmm12
    mulss xmm9, xmm7
    addss xmm9, [rdi+4]
    movss [rdi+4], xmm9
    movss xmm9, xmm13
    mulss xmm9, xmm7                # each in the middle
    mov ecx, 2
42: lea eax, [rdx-1]
    cmp ecx, eax
    jge 421f
    movss xmm12, [rdi+rcx*4]
    addss xmm12, xmm9
    movss [rdi+rcx*4], xmm12
    inc ecx
    jmp 42b
421: lea eax, [rdx-3]
    cvtsi2ss xmm12, eax
    mulss xmm12, xmm13
    addss xmm11, xmm12              # a2
    movss xmm12, [f_one]
    subss xmm12, xmm11
    subss xmm12, xmm10
    mulss xmm12, xmm7
    addss xmm12, [rdi+rdx*4-4]
    movss [rdi+rdx*4-4], xmm12
43: mulss xmm10, xmm7
    addss xmm10, [rdi+rdx*4]
    movss [rdi+rdx*4], xmm10
5:  inc r8d
    jmp 3b
6:  add rbx, 16
    jmp 1b
7:  # what is covered of a pixel is the sum of all up to it
    xor ebx, ebx
8:  cmp ebx, r14d
    jge 99f
    xorps xmm0, xmm0
    xor ecx, ecx
9:  cmp ecx, r13d
    jge 98f
    addss xmm0, [r15+rcx*4]
    xorps xmm1, xmm1
    subss xmm1, xmm0
    maxss xmm1, xmm0
    cmp dword ptr [rbp+v0], 0
    je 97f
    # one is inside, two is outside again
    movss xmm2, xmm1
    mulss xmm2, [f_half]
    cvttss2si eax, xmm2
    add eax, eax
    cvtsi2ss xmm2, eax
    subss xmm1, xmm2
    ucomiss xmm1, [f_one]
    jbe 97f
    movss xmm2, [f_two]
    subss xmm2, xmm1
    movss xmm1, xmm2
97: minss xmm1, [f_one]
    mulss xmm1, [f_255]
    cvtss2si eax, xmm1
    mov [r12], al
    inc r12
    inc ecx
    jmp 9b
98: mov eax, [rbp+v1]
    lea r15, [r15+rax*4]
    inc ebx
    jmp 8b
99: done
.section .rodata
.balign 4
f_onehalf: .float 1.5
