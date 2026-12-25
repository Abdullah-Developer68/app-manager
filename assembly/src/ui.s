# What the window is made of. Everything is drawn anew from the state each time: a page is a function that sets a box, draws it and says
# what a click on it does. Which of these places the pointer is over is known from the time before.
.include "macros.inc"
.include "ui.inc"

.set FONT_BYTES, 128
.set FONT_UPEM, 8

.section .bss
.globl row_h, toolbar_h, nav_h, nav_step
.balign 4
row_h: .skip 4                      # of a row of the list, in whole pixels
toolbar_h: .skip 4
nav_h: .skip 4
nav_step: .skip 4
.balign 16
.globl dev_k, bx_x, bx_y, bx_w, bx_h, view, dry, zones, zone_count, hot, down, focus, focus_seen, screen_scale, spins, spin_box, mouse_x, mouse_y
bx_x: .skip 4                       # the box that is worked on, in units
bx_y: .skip 4
bx_w: .skip 4
bx_h: .skip 4
view: .skip 16                      # what can be seen of the page, in pixels; `clip` is as much of it as has to be drawn again
dry: .skip 4                        # nothing is drawn: somebody wants to know only how high it would be
screen_scale: .skip 4               # in 120ths
dev_k: .skip 8
.set ZONES, 1024
zones: .skip ZONES*Z_BYTES
zone_count: .skip 8
hot: .skip 16                       # what is under the pointer: what a click there does, and with what
down: .skip 16                      # what the button was pressed on
focus: .skip 16                     # what has the keyboard
focus_seen: .skip 8                 # and shows it, because the keyboard was used to get there
mouse_x: .skip 4                    # pixels
mouse_y: .skip 4
spins: .skip 8                      # something turns
.balign 16
spin_box: .skip 16                  # where, in pixels
.set ICON_SIZES, 8
icon_kept: .skip I_COUNT*ICON_SIZES*16
.balign 16
spin_mask: .skip 128*128

.section .rodata
.balign 4
u_half: .float 0.5
u_64: .float 64
u_i64: .float 0.015625
u_24: .float 24
u_i120: .float 0.00833333333
u_i7680: .float 0.000130208333

# edi: the scale of the screen in 120ths
leaf set_scale
    mov [screen_scale], edi
    mov eax, edi
    shl rax, 32
    xor edx, edx
    mov ecx, 7680
    div rcx
    mov [dev_k], rax
    cvtsi2ss xmm0, edi
    mulss xmm0, [u_i7680]
    movss [px_unit], xmm0
    # what adds up down a list is a whole number of pixels, as in GPUI
    mov eax, ROW
    call whole
    mov [row_h], eax
    mov eax, TOOLBAR
    call whole
    mov [toolbar_h], eax
    mov eax, 2*U
    call whole
    mov [nav_step], eax
    mov eax, 34*U
    call whole
    mov [nav_h], eax
    add [nav_step], eax
    push rdi
    mov edi, offset icon_kept
    mov ecx, I_COUNT*ICON_SIZES*2
    xor eax, eax
    rep stosq
    pop rdi
    jmp letters_forget

# eax: units → eax: units that make whole pixels. Changes ecx and edx too.
leaf whole
    call dev
    imul eax, eax, 7680
    mov ecx, [screen_scale]
    shr ecx, 1
    add eax, ecx
    xor edx, edx
    div dword ptr [screen_scale]
    ret
# eax: units → eax: pixels. A half goes to the lower one, as in GPUI. Changes nothing else.
leaf dev
    cdqe
    imul rax, [dev_k]
    push rcx
    mov ecx, 0x7fffffff
    add rax, rcx
    pop rcx
    sar rax, 32
    ret
# → edi, esi, edx, ecx: the box in pixels
leaf box_dev
    mov eax, [bx_x]
    call dev
    mov edi, eax
    mov eax, [bx_y]
    call dev
    mov esi, eax
    mov eax, [bx_x]
    add eax, [bx_w]
    call dev
    mov edx, eax
    mov eax, [bx_y]
    add eax, [bx_h]
    call dev
    mov ecx, eax
    # a line is as thick wherever it is
    cmp dword ptr [bx_w], U
    jne 1f
    call line_dev
    lea edx, [rdi+rax]
1:  cmp dword ptr [bx_h], U
    jne 2f
    call line_dev
    lea ecx, [rsi+rax]
2:  ret
# → eax: how many pixels thick a line is
leaf line_dev
    mov eax, U
    call dev
    test eax, eax
    jnz 1f
    inc eax
1:  ret
# esi: units → xmm0: pixels, not rounded
leaf units_float
    cvtsi2ss xmm0, esi
    mulss xmm0, [px_unit]
    ret

# edi: colour, esi: radius
leaf box_fill
    mov edx, edi
# edi: colour above, edx: below
leaf box_fill2
    cmp dword ptr [dry], 0
    jne 1f
    push rdx
    push rdi
    sub rsp, 8
    call units_float
    call box_dev
    add rsp, 8
    pop r8
    pop r9
    mov eax, 0
    sub rsp, 8
    call round_box
    add rsp, 8
1:  ret
# edi: colour, esi: radius: a line one pixel wide along its edge
leaf box_edge
    mov r10d, 1
    mov eax, [screen_scale]
    cmp eax, 180
    jbe 1f
    lea r10d, [rax+59]              # (more on a finer screen)
    mov eax, r10d
    xor edx, edx
    mov ecx, 120
    div ecx
    mov r10d, eax
1:  mov eax, 1
# r10d: how wide, in pixels, eax: EDGE or SHINE
leaf box_line
    cmp dword ptr [dry], 0
    jne 1f
    push rax
    push r10
    push rdi
    call units_float
    call box_dev
    pop r8
    pop r10
    pop rax
    mov r9d, r8d
    sub rsp, 8
    call round_box
    add rsp, 8
1:  ret
# The line of light along the upper edge. edi: colour, esi: radius
leaf box_shine
    mov r10d, 1
    mov eax, 2
    jmp box_line
# edi: colour, esi: radius, edx: blur, ecx: how far down it falls
fn box_shadow, 4
    cmp dword ptr [dry], 0
    jne 9f
    mov [rbp+v0], edi
    mov r12d, edx
    call units_float
    movss [rbp+v1], xmm0
    add [bx_y], ecx
    mov r13d, ecx
    call box_dev
    sub [bx_y], r13d
    cvtsi2ss xmm1, r12d
    mulss xmm1, [px_unit]
    movss xmm0, [rbp+v1]
    mov r8d, [rbp+v0]
    call shadow
9:  done
# The ring around what has the keyboard. esi: radius
fn box_ring, 4
    keep_box rbp+v1
    mov r12d, esi
    sub dword ptr [bx_x], 2*U
    sub dword ptr [bx_y], 2*U
    add dword ptr [bx_w], 4*U
    add dword ptr [bx_h], 4*U
    mov eax, 2*U
    call dev
    mov r10d, eax
    mov edi, [pal+P_ACCENT]
    and edi, 0xffffff
    or edi, 0xBF000000
    lea esi, [r12+2*U]
    mov eax, 1
    call box_line
    take_box rbp+v1
    done

# Glass that something sits on: lit from above, with a bright upper edge. esi: radius
fn glass_pill
    mov r12d, esi
    mov edi, 0x59000000
    mov ecx, 0x1A000000
    cmp dword ptr [dark], 0
    cmove edi, ecx
    mov esi, r12d
    mov edx, 3*U
    mov ecx, 1*U
    call box_shadow
    mov edi, 0x21FFFFFF
    mov edx, 0x0DFFFFFF
    cmp dword ptr [dark], 0
    jne 1f
    mov edi, 0xF2FFFFFF
    mov edx, 0x9EFFFFFF
1:  mov esi, r12d
    call box_fill2
    mov edi, [pal+P_SHINE]
    mov esi, r12d
    call box_shine
    mov edi, 0x25FFFFFF
    cmp dword ptr [dark], 0
    cmove edi, [pal+P_BORDER]
    mov esi, r12d
    call box_edge
    done

# ---- what can be seen ----
# Only what is inside of the box can be seen from now on. rdi: 32 bytes for what it was before
fn view_in
    mov rbx, rdi
    movups xmm0, [view]
    movups [rbx], xmm0
    movups xmm0, [clip]
    movups [rbx+16], xmm0
    call box_dev
    cmp edi, [view]
    cmovl edi, [view]
    cmp esi, [view+4]
    cmovl esi, [view+4]
    cmp edx, [view+8]
    cmovg edx, [view+8]
    cmp ecx, [view+12]
    cmovg ecx, [view+12]
    mov [view], edi
    mov [view+4], esi
    mov [view+8], edx
    mov [view+12], ecx
    cmp edi, [clip]
    cmovl edi, [clip]
    cmp esi, [clip+4]
    cmovl esi, [clip+4]
    cmp edx, [clip+8]
    cmovg edx, [clip+8]
    cmp ecx, [clip+12]
    cmovg ecx, [clip+12]
    mov [clip], edi
    mov [clip+4], esi
    mov [clip+8], edx
    mov [clip+12], ecx
    done
leaf view_out
    movups xmm0, [rdi]
    movups [view], xmm0
    movups xmm0, [rdi+16]
    movups [clip], xmm0
    ret

# ---- places that can be clicked ----
# The box is one. rdi: what a click does, rsi: with what, edx: Z_… and the pointer over it (C_… << 8), rcx, r8: what it is for, in words
# → eax: HOT, DOWN, FOCUSED
fn zone
    cmp dword ptr [dry], 0
    jne 8f
    mov r12, rdi
    mov r13, rsi
    mov r14d, edx
    mov r15, rcx
    mov rbx, r8
    call box_dev
    cmp edi, [view]
    cmovl edi, [view]
    cmp esi, [view+4]
    cmovl esi, [view+4]
    cmp edx, [view+8]
    cmovg edx, [view+8]
    cmp ecx, [view+12]
    cmovg ecx, [view+12]
    cmp edi, edx
    jge 8f
    cmp esi, ecx
    jge 8f
    mov rax, [zone_count]
    cmp rax, ZONES
    jae 8f
    inc qword ptr [zone_count]
    shl eax, 6
    add eax, offset zones
    mov [rax+Z_X0], edi
    mov [rax+Z_Y0], esi
    mov [rax+Z_X1], edx
    mov [rax+Z_Y1], ecx
    mov [rax+Z_DO], r12
    mov [rax+Z_ARG], r13
    movzx ecx, r14b
    mov [rax+Z_FLAGS], ecx
    shr r14d, 8
    mov [rax+Z_CURSOR], r14d
    mov [rax+Z_TIP], r15
    mov [rax+Z_TIP+8], rbx
    xor eax, eax
    cmp [hot], r12
    jne 2f
    cmp [hot+8], r13
    jne 2f
    # (while the button is held on one thing, nothing else looks as if it could be pressed)
    cmp qword ptr [down], 0
    je 1f
    cmp [down], r12
    jne 2f
    cmp [down+8], r13
    jne 2f
    or eax, DOWN
1:  or eax, HOT
2:  cmp qword ptr [focus_seen], 0
    je 9f
    cmp [focus], r12
    jne 9f
    cmp [focus+8], r13
    jne 9f
    or eax, FOCUSED
9:  done
8:  xor eax, eax
    done
# edi, esi: a point in pixels → rax: the zone there, or 0
leaf zone_at
    mov rcx, [zone_count]
1:  dec rcx
    js 9f
    mov rax, rcx
    shl eax, 6
    add eax, offset zones
    cmp edi, [rax+Z_X0]
    jl 1b
    cmp esi, [rax+Z_Y0]
    jl 1b
    cmp edi, [rax+Z_X1]
    jge 1b
    cmp esi, [rax+Z_Y1]
    jge 1b
    ret
9:  xor eax, eax
    ret

# ---- text ----
# rdi, rsi: text, edx: x, ecx: the upper edge of its line → eax: how wide it is
fn put
    mov r12d, edx
    mov r13d, ecx
    call text_width
    mov ebx, eax
    cmp dword ptr [dry], 0
    jne 9f
    mov edi, r12d
    mov esi, r13d
    xor edx, edx
    mov ecx, [sh_count]
    call put_shaped
9:  mov eax, ebx
    done
# The same, but it ends at x
fn put_right
    mov r12d, edx
    mov r13d, ecx
    call text_width
    mov ebx, eax
    cmp dword ptr [dry], 0
    jne 9f
    cvtss2si eax, dword ptr [sh_width]
    mov edi, r12d
    sub edi, eax
    mov esi, r13d
    xor edx, edx
    mov ecx, [sh_count]
    call put_shaped
9:  mov eax, ebx
    done
# In the middle of the box
fn put_mid
    call text_width
    cmp dword ptr [dry], 0
    jne 9f
    cvtss2si eax, dword ptr [sh_width]
    mov edi, [bx_w]
    sub edi, eax
    sar edi, 1
    add edi, [bx_x]
    mov esi, [bx_h]
    sub esi, [ts_line]
    sar esi, 1
    add esi, [bx_y]
    xor edx, edx
    mov ecx, [sh_count]
    call put_shaped
9:  done
# As much of it as fits into r8d units, with … behind it when that is not all → eax: how wide that is
fn put_cut
    mov r12d, edx
    mov r13d, ecx
    mov r14d, r8d
    test r14d, r14d
    jle 8f
    call text_width
    mov ebx, eax
    cmp eax, r14d
    jle 2f
    # how wide the points are
    mov eax, [ts_font]
    imul edi, eax, FONT_BYTES
    add edi, offset fonts
    mov r15, rdi
    mov esi, 0x2026
    call glyph_of
    push rax
    push rax
    mov rdi, r15
    mov esi, eax
    call glyph_width
    imul eax, [ts_size]
    xor edx, edx
    div dword ptr [r15+FONT_UPEM]
    mov r15d, r14d
    sub r15d, eax
    cvtsi2ss xmm0, r15d             # what is left for the text
    mov rcx, [sh_count]
1:  test rcx, rcx
    jz 11f
    ucomiss xmm0, [sh_x+rcx*4]
    jae 11f
    dec rcx
    jmp 1b
11: pop rdx
    pop rdx
    mov eax, [ts_font]
    shl eax, 16
    or eax, edx
    mov [sh_glyph+rcx*4], eax
    mov byte ptr [sh_goes+rcx], 0
    cvtss2si ebx, dword ptr [sh_x+rcx*4]
    add ebx, r14d
    sub ebx, r15d
    inc rcx
    mov [sh_count], rcx
2:  cmp dword ptr [dry], 0
    jne 9f
    mov edi, r12d
    mov esi, r13d
    xor edx, edx
    mov ecx, [sh_count]
    call put_shaped
9:  mov eax, ebx
    done
8:  xor eax, eax
    done

# In as many lines as it takes. rdi, rsi: text, edx: x, ecx: y, r8d: how wide a line may be → eax: how high they are together
fn put_wrap, 6
    mov [rbp+v0], edx
    mov [rbp+v0+4], ecx
    mov r12, rdi
    mov [rbp+v2], rsi
    cvtsi2ss xmm0, r8d
    movss [rbp+v1], xmm0
    call shape
    mov dword ptr [rbp+v1+4], 0     # height
    xor r13d, r13d                  # first letter of the line
1:  cmp r13, [sh_count]
    jae 9f
    mov r14d, r13d                  # the letter that is looked at
    xor r15d, r15d                  # the last place where the line can end
    movss xmm0, [sh_x+r13*4]
    addss xmm0, [rbp+v1]
    movss [rbp+v3], xmm0            # as far as it may go
2:  cmp r14, [sh_count]
    jae 7f
    mov ecx, [sh_at+r14*4]
    mov al, [r12+rcx]
    cmp al, 32
    je 5f
    cmp r14d, r13d
    je 4f
    # between the one before and this one?
    mov dl, [r12+rcx-1]
    cmp dl, 32
    je 3f
    cmp dl, '-'
    je 21f
    cmp dl, '/'
    jne 22f
    cmp al, 'A'
    jb 4f
    jmp 3f
21: cmp al, '0'
    jb 4f
    cmp al, '9'
    ja 3f
    jmp 4f
22: # behind a long dash
    cmp dl, 0x94
    je 23f
    cmp dl, 0x93
    jne 4f
23: cmp ecx, 3
    jb 4f
    cmp word ptr [r12+rcx-3], 0x80e2
    jne 4f
3:  mov r15d, r14d
4:  movss xmm0, [sh_x+r14*4+4]
    ucomiss xmm0, [rbp+v3]
    ja 6f
5:  inc r14d
    jmp 2b
6:  # too long: up to the last such place, or to here
    test r15d, r15d
    jnz 7f
    mov r15d, r14d
    cmp r15d, r13d
    ja 71f
    inc r15d
    jmp 71f
7:  cmp r14, [sh_count]
    jb 71f
    mov r15d, r14d
71: cmp dword ptr [dry], 0
    jne 8f
    mov edi, [rbp+v0]
    mov esi, [rbp+v0+4]
    add esi, [rbp+v1+4]
    mov edx, r13d
    mov ecx, r15d
    call put_shaped
8:  mov eax, [ts_line]
    add [rbp+v1+4], eax
    mov r13d, r15d
    jmp 1b
9:  mov eax, [rbp+v1+4]
    done

# ---- icons ----
# edi: which, esi: x, edx: y, ecx: its size, all in units, r8d: colour
fn icon, 6
    cmp dword ptr [dry], 0
    jne 9f
    mov r12d, edi
    mov [rbp+v0], r8d
    mov eax, esi
    call dev
    mov r13d, eax
    mov eax, edx
    call dev
    mov r14d, eax
    mov eax, ecx
    call dev
    mov r15d, eax                   # pixels
    mov edi, r13d
    mov esi, r14d
    lea edx, [r13+r15]
    lea ecx, [r14+r15]
    call in_clip
    jno 9f
    # drawn before?
    imul ebx, r12d, ICON_SIZES*16
    add ebx, offset icon_kept
    mov ecx, ICON_SIZES
1:  cmp [rbx], r15
    je 3f
    cmp qword ptr [rbx], 0
    je 2f
    add rbx, 16
    dec ecx
    jnz 1b
    sub rbx, 16                     # (the last place is used again)
2:  mov [rbx], r15
    mov edi, r15d
    imul edi, edi
    call map_private
    mov [rbx+8], rax
    call path_begin
    # its 24 units on that many pixels
    cvtsi2ss xmm0, r15d
    divss xmm0, [u_24]
    movss [matrix], xmm0
    movss [matrix+12], xmm0
    movss [rbp+v1], xmm0
    shl r12d, 4
    mov rdi, [icon_paths+r12]
    mov rsi, [icon_paths+r12+8]
    call path_svg
    movss xmm0, [rbp+v1]
    mov rdi, [rbx+8]
    mov esi, r15d
    mov edx, r15d
    call stroke_mask
3:  mov rdi, [rbx+8]
    mov esi, r13d
    mov edx, r14d
    mov ecx, r15d
    mov r8d, [rbp+v0]
    call mask_at
9:  done
# rdi: a square mask, esi, edx: where to, in pixels, ecx: its side, r8d: colour
fn mask_at, 2
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14d, ecx
    mov r15d, ecx
    mov edi, r8d
    call tint
    mov [rbp+v0], eax
1:  mov edi, r13d
    mov esi, r12d
    mov edx, r14d
    mov ecx, [rbp+v0]
    mov r8, rbx
    call mask_row
    add rbx, r14
    inc r13d
    dec r15d
    jnz 1b
    done

# The arc that turns while something is waited for. esi: x, edx: y, ecx: its size, r8d: colour
fn spinner, 6
    cmp dword ptr [dry], 0
    jne 9f
    mov [rbp+v0], r8d
    mov eax, esi
    call dev
    mov r13d, eax
    mov eax, edx
    call dev
    mov r14d, eax
    mov eax, ecx
    call dev
    mov r15d, eax
    # where something turns has to be drawn again and again
    mov edi, r13d
    mov esi, r14d
    lea edx, [r13+r15]
    lea ecx, [r14+r15]
    cmp edi, [view+8]
    jge 9f
    cmp esi, [view+12]
    jge 9f
    cmp qword ptr [spins], 0
    jne 1f
    mov dword ptr [spin_box], 0x7fffffff
    mov dword ptr [spin_box+4], 0x7fffffff
    mov dword ptr [spin_box+8], 0
    mov dword ptr [spin_box+12], 0
1:  mov qword ptr [spins], 1
    cmp edi, [spin_box]
    cmovg edi, [spin_box]
    mov [spin_box], edi
    cmp esi, [spin_box+4]
    cmovg esi, [spin_box+4]
    mov [spin_box+4], esi
    cmp edx, [spin_box+8]
    cmovl edx, [spin_box+8]
    mov [spin_box+8], edx
    cmp ecx, [spin_box+12]
    cmovl ecx, [spin_box+12]
    mov [spin_box+12], ecx
    # once around in 900 ms
    call ticks
    xor edx, edx
    mov ecx, 900
    div rcx
    cvtsi2sd xmm0, edx
    mulsd xmm0, [turn]
    movsd [rbp+v1], xmm0
    fld qword ptr [rbp+v1]
    fsincos
    fstp dword ptr [rbp+v2]
    fstp dword ptr [rbp+v2+4]
    call path_begin
    cvtsi2ss xmm0, r15d
    divss xmm0, [u_24]
    movss [rbp+v3], xmm0
    movss xmm1, [rbp+v2]
    mulss xmm1, xmm0                # cos
    movss xmm2, [rbp+v2+4]
    mulss xmm2, xmm0                # sin
    movss [matrix], xmm1
    movss [matrix+4], xmm2
    movss [matrix+12], xmm1
    xorps xmm3, xmm3
    subss xmm3, xmm2
    movss [matrix+8], xmm3
    # around its middle
    movss xmm4, [u_12]
    movss xmm5, xmm0
    mulss xmm5, xmm4
    movss xmm6, xmm1
    addss xmm6, xmm3
    mulss xmm6, xmm4
    movss xmm7, xmm5
    subss xmm7, xmm6
    movss [matrix+16], xmm7
    movss xmm6, xmm1
    addss xmm6, xmm2
    mulss xmm6, xmm4
    subss xmm5, xmm6
    movss [matrix+20], xmm5
    mov rdi, [icon_paths+I_LOADER*16]
    mov rsi, [icon_paths+I_LOADER*16+8]
    call path_svg
    mov eax, 128
    cmp r15d, eax
    cmova r15d, eax
    movss xmm0, [rbp+v3]
    mov edi, offset spin_mask
    mov esi, r15d
    mov edx, r15d
    call stroke_mask
    mov edi, offset spin_mask
    mov esi, r13d
    mov edx, r14d
    mov ecx, r15d
    mov r8d, [rbp+v0]
    call mask_at
9:  done
.section .rodata
.balign 8
turn: .double 0.006981317007977318
u_12: .float 12

# ---- controls ----
# An icon that can be pressed, in the middle of the box. rdi: what it does, rsi: with what, edx: icon, rcx, r8: what it is for,
# r9d: its size → eax as `zone`
fn icon_button, 4
    mov r12d, edx
    mov r13d, r9d
    mov edx, Z_TAB|C_HAND<<8
    call zone
    mov r14d, eax
    test r14d, FOCUSED
    jz 1f
    mov esi, RADIUS
    call box_ring
1:  test r14d, HOT
    jz 3f
    mov edi, [pal+P_HOVER]
    test r14d, DOWN
    cmovnz edi, [pal+P_PRESSED]
    mov esi, RADIUS
    call box_fill
3:  mov edi, r12d
    mov ecx, r13d
    mov r8d, [pal+P_TEXT2]
    call icon_mid
    mov eax, r14d
    done
# An icon in the middle of the box. edi: which, ecx: size, r8d: colour
leaf icon_mid
    mov esi, [bx_w]
    sub esi, ecx
    sar esi, 1
    add esi, [bx_x]
    mov edx, [bx_h]
    sub edx, ecx
    sar edx, 1
    add edx, [bx_y]
    jmp icon

# ---- buttons with words ----
# rdi, rsi: words, edx: PLAIN…, rcx: what it does, r8: with what; in the box, with the text size that is set; eax as `zone`
fn button, 4
    mov [rbp+v0], rdi
    mov [rbp+v1], rsi
    mov r12d, edx
    mov eax, [opacity]
    mov [rbp+v2], eax
    xor r14d, r14d
    test r12d, OFF
    jnz 1f
    mov rdi, rcx
    mov rsi, r8
    mov edx, Z_TAB|C_HAND<<8
    xor ecx, ecx
    xor r8d, r8d
    call zone
    mov r14d, eax
    test r14d, FOCUSED
    jz 2f
    mov esi, RADIUS
    call box_ring
    jmp 2f
1:  imul eax, dword ptr [opacity], 115
    shr eax, 8
    mov [opacity], eax
2:  test r14d, DOWN
    jz 21f
    imul eax, dword ptr [opacity], 205
    shr eax, 8
    mov [opacity], eax
21: and r12d, 3
    mov edi, [pal+P_RAISED]
    mov ebx, [pal+P_TEXT]
    movss xmm0, [b_plain]
    cmp r12d, PLAIN
    je 3f
    mov edi, [pal+P_ACCENT]
    cmp r12d, ACCENT
    je 22f
    mov edi, [pal+P_DANGER]
22: mov ebx, [pal+P_ONFILL]
    movss xmm0, [b_filled]
3:  test r14d, HOT
    jz 4f
    call faded
    mov edi, eax
4:  mov esi, RADIUS
    call box_fill
    cmp r12d, PLAIN
    jne 5f
    edge P_BORDER, RADIUS
5:  cmp dword ptr [button_ink], 0
    je 6f
    mov ebx, [button_ink]
    mov dword ptr [button_ink], 0
6:  mov [ts_color], ebx
    mov dword ptr [ts_font], MEDIUM
    mov rdi, [rbp+v0]
    mov rsi, [rbp+v1]
    call put_mid
    mov eax, [rbp+v2]
    mov [opacity], eax
    mov eax, r14d
    done
.section .rodata
.balign 4
b_plain: .float 1.9
b_filled: .float 0.88
.section .bss
.balign 4
.globl button_ink
button_ink: .skip 4                 # the next button has this colour of text, if not 0
# rdi, rsi: words → eax: how wide a button with them is
leaf button_width
    mov dword ptr [ts_font], MEDIUM
    call text_width
    add eax, 34*U
    ret

# A row of choices. rdi: their words (see `strs`), esi: which is chosen, edx: x, ecx: y, r8: what a click does; it is called with
# r9 + (the place of the choice << 48) → eax: how wide it is
fn segmented, 10
    mov [rbp+v0], rdi
    mov [rbp+v1], esi
    mov [rbp+v1+4], edx
    mov [rbp+v2], ecx
    mov [rbp+v3], r8
    mov [rbp+v4], r9
    mov dword ptr [ts_size], 12*U
    mov dword ptr [ts_font], REGULAR
    # how wide all are
    mov rbx, rdi
    mov r12d, 4*U                   # (3 around it, 2 between, and none behind the last)
1:  cmp qword ptr [rbx], 0
    je 2f
    inv text_width, [rbx], [rbx+8]
    lea r12d, [r12+rax+28*U]
    add rbx, 16
    jmp 1b
2:  mov eax, [rbp+v1+4]
    mov ecx, [rbp+v2]
    at eax, ecx, r12d, 34*U
    fill P_PRESSED, 10*U
    mov r13d, [rbp+v1+4]
    add r13d, 3*U
    xor r14d, r14d
    mov rbx, [rbp+v0]
3:  cmp qword ptr [rbx], 0
    je 9f
    inv text_width, [rbx], [rbx+8]
    lea r15d, [rax+26*U]
    mov ecx, [rbp+v2]
    add ecx, 3*U
    at r13d, ecx, r15d, 28*U
    mov rdi, rbx
    mov esi, r14d
    mov edx, [rbp+v1]
    mov rcx, [rbp+v3]
    mov r8, [rbp+v4]
    call option
    lea r13d, [r13+r15+2*U]
    inc r14d
    add rbx, 16
    jmp 3b
9:  mov eax, r12d
    done
# One of them, in the box. rdi: its words, esi: its place, edx: the chosen one, rcx, r8: what a click does
fn option
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov rdi, rcx
    mov rax, r12
    shl rax, 48
    lea rsi, [r8+rax]
    mov edx, Z_TAB|C_HAND<<8
    xor ecx, ecx
    xor r8d, r8d
    call zone
    mov r14d, eax
    test r14d, FOCUSED
    jz 1f
    mov esi, 7*U
    call box_ring
1:  mov eax, [pal+P_TEXT2]
    test r14d, HOT
    cmovnz eax, [pal+P_TEXT]
    cmp r12d, r13d
    jne 2f
    mov esi, 7*U
    call glass_pill
    mov eax, [pal+P_TEXT]
2:  mov [ts_color], eax
    mov dword ptr [ts_size], 12*U
    mov dword ptr [ts_font], REGULAR
    inv put_mid, [rbx], [rbx+8]
    done
# The same in columns of equal width, for more choices than fit in a row. As `segmented`, with the width in the box (x, y and w are
# taken from it) and edx: columns → eax: how high it is
fn choice_grid, 10
    mov [rbp+v0], rdi
    mov [rbp+v1], esi
    mov r12d, edx                   # columns
    mov [rbp+v3], r8
    mov [rbp+v4], r9
    keep_box rbp+v6
    # rows
    mov rbx, rdi
    xor eax, eax
1:  cmp qword ptr [rbx], 0
    je 2f
    inc eax
    add rbx, 16
    jmp 1b
2:  add eax, r12d
    dec eax
    xor edx, edx
    div r12d
    imul eax, eax, 30*U
    add eax, 4*U
    mov [rbp+v2], eax
    mov [bx_h], eax
    fill P_PRESSED, 10*U
    # the width of one
    mov eax, [rbp+v6+8]
    sub eax, 4*U
    xor edx, edx
    div r12d
    mov r13d, eax                   # with the gap behind it
    xor r14d, r14d
    mov rbx, [rbp+v0]
3:  cmp qword ptr [rbx], 0
    je 9f
    mov eax, r14d
    xor edx, edx
    div r12d
    imul edx, r13d
    imul eax, eax, 30*U
    add edx, [rbp+v6]
    add edx, 3*U
    add eax, [rbp+v6+4]
    lea ecx, [rax+3*U]
    lea r15d, [r13-2*U]
    at edx, ecx, r15d, 28*U
    mov rdi, rbx
    mov esi, r14d
    mov edx, [rbp+v1]
    mov rcx, [rbp+v3]
    mov r8, [rbp+v4]
    call option
    inc r14d
    add rbx, 16
    jmp 3b
9:  take_box rbp+v6
    mov eax, [rbp+v2]
    done

# A box to tick, 16 by 16. edi: x, esi: y, edx: whether it is
fn checkbox, 2
    mov r12d, edx
    at edi, esi, 16*U, 16*U
    test r12d, r12d
    jz 1f
    fill P_ACCENT, 5*U
    mov edi, I_CHECK
    mov ecx, 12*U
    mov r8d, [pal+P_ONFILL]
    call icon_mid
    done
1:  edge P_TEXT3, 5*U
    done
# A round one of which only one is chosen
fn radio, 2
    mov r12d, edx
    at edi, esi, 16*U, 16*U
    test r12d, r12d
    jnz 1f
    edge P_TEXT3, ROUND
    done
1:  mov eax, 5*U
    call dev
    mov r10d, eax
    mov edi, [pal+P_ACCENT]
    mov esi, ROUND
    mov eax, 1
    call box_line
    done
# A thin bar in the box, full up to edi of 1000. esi: colour
fn bar, 2
    mov r12d, edi
    mov r13d, esi
    fill P_PRESSED, ROUND
    mov eax, 1000
    cmp r12d, eax
    cmovg r12d, eax
    test r12d, r12d
    jle 9f
    mov eax, [bx_w]
    mov r14d, eax
    imul r12
    mov ecx, 1000
    idiv ecx
    mov [bx_w], eax
    mov edi, r13d
    mov esi, ROUND
    call box_fill
    mov [bx_w], r14d
9:  done

# ---- the words that come up under the pointer ----
# rdi, rsi: words, edx, ecx: where the pointer is, r8d, r9d: how large the window is, all in units
fn tooltip, 6
    mov [rbp+v0], rdi
    mov [rbp+v1], rsi
    mov r12d, edx
    mov r13d, ecx
    mov [rbp+v2], r8d
    mov [rbp+v3], r9d
    style 12*U, REGULAR, P_TEXT
    line_height 19*U
    inv text_width, [rbp+v0], [rbp+v1]
    mov ecx, 278*U
    cmp eax, ecx
    cmovg eax, ecx
    mov r14d, eax                   # of the text
    mov dword ptr [dry], 1
    mov r8d, eax
    inv put_wrap, [rbp+v0], [rbp+v1], 0, 0
    mov dword ptr [dry], 0
    lea r15d, [rax+14*U]
    lea ebx, [r14+22*U]
    # beside the pointer, on the side where there is room
    lea eax, [r12+U]
    lea ecx, [rax+rbx]
    cmp ecx, [rbp+v2]
    jle 1f
    mov eax, r12d
    sub eax, ebx
    sub eax, U
    mov ecx, 0
    cmovs eax, ecx
1:  lea edx, [r13+U]
    lea ecx, [rdx+r15]
    cmp ecx, [rbp+v3]
    jle 2f
    mov edx, r13d
    sub edx, r15d
    sub edx, U
    mov ecx, 0
    cmovs edx, ecx
2:  mov ecx, eax
    at ecx, edx, ebx, r15d
    mov edi, 0x59000000
    mov esi, RADIUS
    mov edx, 14*U
    mov ecx, 4*U
    call box_shadow
    fill P_CARD, RADIUS
    edge P_BORDER, RADIUS
    mov edx, [bx_x]
    add edx, 11*U
    mov ecx, [bx_y]
    add ecx, 7*U
    mov r8d, r14d
    mov rdi, [rbp+v0]
    mov rsi, [rbp+v1]
    call put_wrap
    done
