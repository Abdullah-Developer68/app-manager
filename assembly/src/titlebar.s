# Title bars, and edges to resize by, for windows whose program leaves them to the desktop: GNOME does not draw them for windows like
# these. Both are surfaces of their own that belong to that of the window.
.include "macros.inc"
.include "layer.inc"

.set U, 64
.set CORNER, 26                     # this far from a corner, both edges are meant
.set BUTTON, 32                     # how wide a button is
.set SIDE, 4                        # what is left beside them
.set ROOM, 10                       # around the title
.set DOUBLE_CLICK, 400
.set MINIMIZE, 1
.set MAXIMIZE, 2
.set CLOSE, 3

.set LEFT, 0x110
.set RIGHT, 0x111

.section .bss
.balign 8
free_bars: .skip 8
clear: .skip 8                      # a picture with nothing to see
at_scale: .skip 8                   # what the letters were made for
buttons: .skip 8*8                  # of the bar that is worked on: which, and where the middle of it is
button_count: .skip 8
on_edges: .skip 8                   # the pointer is on the border, not on the bar
on_x: .skip 4                       # where, in units
on_y: .skip 4
on_serial: .skip 8                  # number of its coming there
on_shown: .skip 8                   # which pointer is shown there, -1: none yet
.set LINES, 64                      # the picture of a button is this wide and high
lines: .skip LINES*LINES

.section .text
# rdi: surface → eax: units its title bar takes
leaf bar_height
    xor eax, eax
    cmp qword ptr [rdi+S_BAR], 0
    je 1f
    test dword ptr [rdi+S_STATE], FULLSCREEN
    jnz 1f
    mov eax, BAR_HIGH
1:  ret
# (what the desktop says about our own surfaces is of no use, but this tells them from others)
leaf bar_tells
    ret
# edi: an object → rax: the title bar it is a part of, or 0
leaf bar_of
    xor eax, eax
    cmp edi, OWN_IDS
    jb 1f
    cmp edi, OWN_IDS*2
    jae 1f
    shl edi, 4
    cmp qword ptr [objects+rdi], offset bar_tells
    cmove rax, [objects+rdi+8]
1:  ret

# rdi: surface of a window that needs one
fn bar_new
    mov r12, rdi
    cmp dword ptr [w_subs], 0
    je 9f
    cmp qword ptr [r12+S_BAR], 0
    jne 9f
    mov rbx, [free_bars]
    test rbx, rbx
    jz 1f
    mov rax, [rbx+B_NEXT]
    mov [free_bars], rax
    jmp 2f
1:  mov edi, BAR_BYTES
    call alloc
    mov rbx, rax
2:  mov rdi, rbx
    mov ecx, BAR_BYTES/8
    xor eax, eax
    rep stosq
    mov [rbx+B_OF], r12
    mov [r12+S_BAR], rbx
    lea r13, [rbx+B_EDGES]
    call piece_new
    req [r13+PIECE_SUB], 1, -EDGE, -BAR_HIGH-EDGE
    req [r13+PIECE_SUB], 3, [r12+S_ID]
    lea r13, [rbx+B_BARS]
    call piece_new
    req [r13+PIECE_SUB], 1, 0, -BAR_HIGH
9:  done
# rbx: title bar, r13: the part of it, r12: surface of the window
fn piece_new
    inv wl_new, "offset bar_tells", rbx
    mov [r13+PIECE_SURF], eax
    req [w_compositor], 0, eax
    inv wl_new, "offset wl_nobody", 0
    mov [r13+PIECE_SUB], eax
    req [w_subs], 1, eax, [r13+PIECE_SURF], [r12+S_ID]
    inv wl_new, "offset wl_nobody", 0
    mov [r13+PIECE_VIEW], eax
    req [w_views], 1, eax, [r13+PIECE_SURF]
    done
fn piece_free
    inv wl_listen, [r13+PIECE_SURF], "offset wl_nobody", 0
    req [r13+PIECE_VIEW], 0
    req [r13+PIECE_SUB], 0
    req [r13+PIECE_SURF], 0
    done
# rdi: surface: it has none any more
fn bar_free
    mov r12, rdi
    mov rbx, [r12+S_BAR]
    test rbx, rbx
    jz 9f
    mov qword ptr [r12+S_BAR], 0
    lea r13, [rbx+B_BARS]
    call piece_free
    lea r13, [rbx+B_EDGES]
    call piece_free
    cmp [pt_bar], rbx
    jne 1f
    mov qword ptr [pt_bar], 0
1:  mov rax, [free_bars]
    mov [rbx+B_NEXT], rax
    mov [free_bars], rbx
9:  done

# rdi: surface, esi, edx: size of its window, in units: draws everything, to be shown with the window's next picture → eax: how high it is
fn bar_fit
    mov r12, rdi
    mov rbx, [r12+S_BAR]
    mov r14d, esi
    mov r15d, edx
    inv bar_height, r12
    test eax, eax
    jnz 1f
    lea r13, [rbx+B_BARS]
    call piece_hide
    lea r13, [rbx+B_EDGES]
    call piece_hide
    xor eax, eax
    done
1:  mov [rbx+B_WIDE], r14d
    mov [rbx+B_HIGH], r15d
    # one size only: it can neither be resized nor made as large as the screen
    mov rax, [r12+S_WIN]
    xor ecx, ecx
    cmp dword ptr [rax+W_HINTS], 3
    jne 2f
    mov rdx, [rax+W_MINW]
    cmp rdx, [rax+W_MAXW]
    sete cl
2:  mov [rbx+B_FIXED], ecx
    lea r13, [rbx+B_BARS]
    req [r13+PIECE_VIEW], 2, r14d, BAR_HIGH
    call bar_draw
    lea r13, [rbx+B_EDGES]
    cmp dword ptr [rbx+B_FIXED], 0
    jne 3f
    test dword ptr [r12+S_STATE], MAXIMIZED
    jz 4f
3:  call piece_hide
    jmp 9f
4:  add r14d, 2*EDGE
    add r15d, BAR_HIGH+2*EDGE
    req [r13+PIECE_VIEW], 2, r14d, r15d
    cmp dword ptr [r13+PIECE_SHOWN], 0
    jne 5f
    call clear_one
    mov dword ptr [r13+PIECE_SHOWN], 1
    req [r13+PIECE_SURF], 1, [clear], 0, 0
    req [r13+PIECE_SURF], 9, 0, 0, 1, 1
5:  req [r13+PIECE_SURF], 6
9:  mov eax, BAR_HIGH
    done
leaf piece_hide
    cmp dword ptr [r13+PIECE_SHOWN], 0
    je 1f
    mov dword ptr [r13+PIECE_SHOWN], 0
    req [r13+PIECE_SURF], 1, 0, 0, 0
    req [r13+PIECE_SURF], 6
1:  ret
.section .rodata
bar_mem: .asciz "app-manager-title-bar"
# edi, esi: width and height → rax: memory for a picture, edx: its buffer. The buffer goes when the desktop has done with it.
fn picture_new, 2
    mov r12d, edi
    mov r13d, esi
    imul edi, esi
    shl edi, 2
    mov r14d, edi
    mov edi, offset bar_mem
    mov esi, 1
    sys 319                         # memfd_create
    test eax, eax
    js 9f
    mov ebx, eax
    mov edi, ebx
    mov esi, r14d
    sys 77                          # ftruncate
    xor edi, edi
    mov esi, r14d
    mov edx, 3
    mov r10d, 1
    mov r8d, ebx
    xor r9d, r9d
    sys 9
    cmp rax, -4096
    ja 8f
    mov [rbp+v0], rax
    inv wl_new, "offset wl_nobody", 0
    mov r15d, eax
    req [w_shm], 0, eax, r14d
    inv wl_flush, rbx
    inv sys_close, rbx
    inv wl_new, "offset picture_done", 0
    mov ebx, eax
    lea ecx, [r12*4]
    req r15d, 0, ebx, 0, r12d, r13d, ecx, 0
    req r15d, 1
    mov rax, [rbp+v0]
    mov edx, ebx
    done
8:  inv sys_close, rbx
9:  no
leaf picture_done
    test esi, esi
    jnz 1f
    req ecx, 0
1:  ret
fn clear_one, 1
    cmp dword ptr [clear], 0
    jne 9f
    inv picture_new, 1, 1
    test rax, rax
    jz 9f
    mov [clear], edx
    mov esi, 4096
    mov rdi, rax
    call unmap
    inv wl_listen, [clear], "offset wl_nobody", 0
9:  done

# ---- how it looks ----
.section .rodata
.balign 4
# of a dark and of a light desktop, in front and behind: what the bar is made of, and its title
bar_colours: .long 0xFFFAFAFA, 0x73000000, 0xFFEBEBEB, 0xD9000000, 0xFF242424, 0x80FFFFFF, 0xFF303030, 0xFFFFFFFF
f_u120: .float 0.00833333333
f_half: .float 0.5
f_line: .float 0.625                # half of how thick lines are, in units
f_one: .float 1
f_255: .float 255

# rbx: title bar, r12: surface of its window
fn bar_draw, 6
    mov edi, [rbx+B_WIDE]
    mov esi, [r12+S_SCALE]
    call pixels_for
    mov r14d, eax                   # wide
    mov edi, BAR_HIGH
    mov esi, [r12+S_SCALE]
    call pixels_for
    mov r15d, eax                   # high
    inv picture_new, r14, r15
    test rax, rax
    jz 9f
    mov [rbp+v0], rax
    mov [rbp+v1], edx
    mov eax, [r12+S_SCALE]
    cmp [at_scale], eax
    je 1f
    mov [at_scale], eax
    inv set_scale, rax
1:  mov rax, [rbp+v0]
    mov [fb], rax
    mov [fb_w], r14d
    mov [fb_h], r15d
    mov qword ptr [clip], 0
    mov [clip+8], r14d
    mov [clip+12], r15d
    mov dword ptr [opacity], 255
    mov eax, [desk_dark]
    shl eax, 1
    test dword ptr [r12+S_STATE], ACTIVE
    jz 2f
    inc eax
2:  lea r13, [bar_colours+rax*8]
    # the upper corners are round like those of other windows, unless they are the screen's
    xorps xmm0, xmm0
    mov ecx, r15d
    test dword ptr [r12+S_STATE], MAXIMIZED
    jnz 3f
    mov eax, 10
    call bar_scaled
    add ecx, r15d
3:  xor edi, edi
    xor esi, esi
    mov edx, r14d
    mov r8d, [r13]
    mov r9d, r8d
    xor eax, eax
    call round_box
    # the buttons
    call buttons_find
    mov dword ptr [rbp+v2], 0       # what is left between those on the left and those on the right, in units
    mov eax, [rbx+B_WIDE]
    mov [rbp+v2+4], eax
    xor eax, eax
4:  mov [rbp+v3], eax
    cmp eax, [button_count]
    jae 6f
    mov ecx, [buttons+rax*8+4]
    lea edx, [rcx*2]
    cmp edx, [rbx+B_WIDE]
    jge 5f
    add ecx, BUTTON/2
    cmp ecx, [rbp+v2]
    cmovl ecx, [rbp+v2]
    mov [rbp+v2], ecx
    jmp 51f
5:  sub ecx, BUTTON/2
    cmp ecx, [rbp+v2+4]
    cmovg ecx, [rbp+v2+4]
    mov [rbp+v2+4], ecx
51: call button_draw
    mov eax, [rbp+v3]
    inc eax
    jmp 4b
6:  # the title: in the middle of the window where possible, otherwise between the buttons
    mov rax, [r12+S_WIN]
    mov esi, [rax+W_TITLE_LEN]
    test esi, esi
    jz 8f
    cmp qword ptr [fonts_ready], 0
    je 8f
    mov dword ptr [ts_size], 853    # 10 points
    mov dword ptr [ts_font], 2
    mov dword ptr [ts_line], BAR_HIGH*U
    mov ecx, [r13+4]
    mov [ts_color], ecx
    add dword ptr [rbp+v2], ROOM
    sub dword ptr [rbp+v2+4], ROOM
    lea rdi, [rax+W_TITLE]
    call text_width
    mov ecx, [rbx+B_WIDE]
    shl ecx, 6
    sub ecx, eax
    sar ecx, 1
    mov edx, [rbp+v2+4]
    shl edx, 6
    mov r8d, edx
    sub edx, eax
    cmp ecx, edx
    cmovg ecx, edx
    mov edx, [rbp+v2]
    shl edx, 6
    cmp ecx, edx
    cmovl ecx, edx
    sub r8d, edx
    cmp r8d, 20*U
    jl 8f
    mov edx, ecx
    mov rax, [r12+S_WIN]
    lea rdi, [rax+W_TITLE]
    mov esi, [rax+W_TITLE_LEN]
    xor ecx, ecx
    call put_cut
8:  # it is shown
    mov rdi, [rbp+v0]
    mov esi, r14d
    imul esi, r15d
    shl esi, 2
    call unmap
    lea r13, [rbx+B_BARS]
    mov dword ptr [r13+PIECE_SHOWN], 1
    req [r13+PIECE_SURF], 1, [rbp+v1], 0, 0
    req [r13+PIECE_SURF], 9, 0, 0, r14d, r15d
    req [r13+PIECE_SURF], 6
9:  done
# eax: units, r12: surface → xmm0: pixels. Changes nothing else.
leaf bar_scaled
    cvtsi2ss xmm0, eax
    cvtsi2ss xmm1, dword ptr [r12+S_SCALE]
    mulss xmm0, xmm1
    mulss xmm0, [f_u120]
    ret
# rbx: title bar: `buttons`: those it has, and the middle of each, in units
fn buttons_find
    mov qword ptr [button_count], 0
    mov r13d, [buttons_left]
    mov r14d, SIDE+BUTTON/2
    mov r15d, BUTTON
    call 5f
    # those on the right are counted from the end
    mov eax, [buttons_right]
    xor r13d, r13d
1:  test eax, eax
    jz 2f
    shl r13d, 8
    movzx ecx, al
    or r13d, ecx
    shr eax, 8
    jmp 1b
2:  mov r14d, [rbx+B_WIDE]
    sub r14d, SIDE+BUTTON/2
    mov r15d, -BUTTON
    call 5f
    done
5:  movzx eax, r13b
    test eax, eax
    jz 6f
    shr r13d, 8
    cmp eax, MAXIMIZE
    jne 51f
    cmp dword ptr [rbx+B_FIXED], 0
    jne 5b
51: mov rcx, [button_count]
    mov [buttons+rcx*8], eax
    mov [buttons+rcx*8+4], r14d
    inc qword ptr [button_count]
    add r14d, r15d
    jmp 5b
6:  ret
# rbx: title bar → eax: the button at on_x, on_y, or 0
fn button_at
    call buttons_find
    xor ecx, ecx
    mov eax, [on_y]
    cmp eax, BAR_HIGH
    jae 9f
1:  cmp ecx, [button_count]
    jae 9f
    mov eax, [on_x]
    sub eax, [buttons+rcx*8+4]
    add eax, BUTTON/2
    cmp eax, BUTTON
    jbe 2f
    inc ecx
    jmp 1b
2:  mov eax, [buttons+rcx*8]
    done
9:  xor eax, eax
    done

# eax: which of `buttons`, rbx: title bar, r12: surface, r13: its colours, r15d: how high it is in pixels
fn button_draw, 6
    mov r14d, [buttons+rax*8]
    # its middle, on a whole pixel, which keeps thin lines sharp
    mov eax, [buttons+rax*8+4]
    call bar_scaled
    cvttss2si eax, xmm0
    mov [rbp+v0], eax
    shr r15d, 1
    cmp [rbx+B_OVER], r14d
    jne 2f
    mov eax, 11
    call bar_scaled
    cvttss2si eax, xmm0
    cvtsi2ss xmm0, eax
    movss xmm1, [f_half]
    addss xmm0, xmm1
    mov r8d, [r13+4]
    or r8d, 0xff000000
    and r8d, 0x1fffffff             # a little of the colour of the title, or more
    cmp [rbx+B_PRESSED], r14d
    jne 1f
    or r8d, 0x40000000
    and r8d, 0x40ffffff
1:  mov r9d, r8d
    mov edi, [rbp+v0]
    mov edx, edi
    sub edi, eax
    lea edx, [rdx+rax+1]
    mov esi, r15d
    mov ecx, r15d
    sub esi, eax
    lea ecx, [rcx+rax+1]
    xor eax, eax
    call round_box
2:  mov edi, offset lines
    mov ecx, LINES*LINES/8
    xor eax, eax
    rep stosq
    mov eax, 4
    call bar_scaled
    cvtss2si ebx, xmm0              # r: how far from the middle
    mov ecx, ebx
    neg ecx
    cmp r14d, MAXIMIZE
    ja 5f
    je 3f
    xor r8d, r8d
    inv line_draw, rcx, rbx, rbx, rbx
    jmp 8f
3:  mov r8d, 1
    test dword ptr [r12+S_STATE], MAXIMIZED
    jnz 4f
    inv line_draw, rcx, rcx, rbx, rcx
    inv line_draw, rbx, , rbx, rbx
    mov ecx, ebx
    neg ecx
    inv line_draw, rcx, rcx, rcx, rbx
    mov ecx, ebx
    neg ecx
    inv line_draw, rcx, rbx, rbx, rbx
    jmp 8f
4:  # one square in front of another
    mov eax, 2
    call bar_scaled
    cvtss2si eax, xmm0
    mov [rbp+v1], eax               # d
    mov r9d, ecx
    add r9d, eax                    # -r+d
    mov r10d, ebx
    sub r10d, eax                   # r-d
    mov [rbp+v2], r9d
    mov [rbp+v3], r10d
    mov edi, ecx
    mov esi, r9d
    mov edx, r10d
    mov ecx, r9d
    call line_draw
    mov edi, [rbp+v3]
    mov esi, [rbp+v2]
    mov edx, [rbp+v3]
    mov ecx, ebx
    call line_draw
    mov edi, ebx
    neg edi
    mov esi, ebx
    mov edx, [rbp+v3]
    mov ecx, ebx
    call line_draw
    mov edi, ebx
    neg edi
    mov esi, [rbp+v2]
    mov edx, edi
    mov ecx, ebx
    call line_draw
    mov edi, [rbp+v2]
    mov esi, ebx
    neg esi
    mov edx, ebx
    mov ecx, esi
    call line_draw
    mov edi, ebx
    mov esi, ebx
    neg esi
    mov edx, ebx
    mov ecx, [rbp+v3]
    call line_draw
    jmp 8f
5:  xor r8d, r8d
    inv line_draw, rcx, rcx, rbx, rbx
    mov ecx, ebx
    neg ecx
    inv line_draw, rbx, , rcx, rbx
8:  mov esi, [rbp+v0]
    sub esi, LINES/2
    lea edx, [r15-LINES/2]
    inv mask_at, "offset lines", , , LINES, [r13+4]
    done
# edi, esi, edx, ecx: from where to where, in pixels from the middle of `lines`, r8d: whether it meets others at its ends, r12: surface.
# Adds a line to the picture. Keeps rcx and r8.
fn line_draw, 6
    mov [rbp+v5], rcx
    mov [rbp+v4], r8
    cvtsi2ss xmm8, edi              # x0
    cvtsi2ss xmm9, esi              # y0
    cvtsi2ss xmm10, edx
    cvtsi2ss xmm11, ecx
    subss xmm10, xmm8               # where to from there
    subss xmm11, xmm9
    movss xmm0, xmm10
    mulss xmm0, xmm0
    movss xmm1, xmm11
    mulss xmm1, xmm1
    addss xmm0, xmm1
    sqrtss xmm12, xmm0              # how long it is
    divss xmm10, xmm12              # its direction
    divss xmm11, xmm12
    # half of how thick it is, and half a pixel
    cvtsi2ss xmm13, dword ptr [r12+S_SCALE]
    mulss xmm13, [f_u120]
    mulss xmm13, [f_line]
    movss xmm14, [f_half]
    maxss xmm13, xmm14
    addss xmm13, xmm14
    # how far beyond its ends it goes
    test r8d, r8d
    jz 1f
    movss xmm14, xmm13
1:  mov ebx, offset lines
    mov r14d, -LINES/2
2:  mov r13d, -LINES/2
3:  cvtsi2ss xmm0, r13d
    cvtsi2ss xmm1, r14d
    subss xmm0, xmm8
    subss xmm1, xmm9
    movss xmm2, xmm0                # along the line
    mulss xmm2, xmm10
    movss xmm3, xmm1
    mulss xmm3, xmm11
    addss xmm2, xmm3
    mulss xmm0, xmm11               # and away from it
    mulss xmm1, xmm10
    subss xmm0, xmm1
    andps xmm0, [f_absolute]
    movss xmm4, xmm13
    subss xmm4, xmm0
    movss xmm5, xmm2
    addss xmm5, xmm14
    minss xmm4, xmm5
    movss xmm5, xmm12
    subss xmm5, xmm2
    addss xmm5, xmm14
    minss xmm4, xmm5
    minss xmm4, [f_one]
    xorps xmm5, xmm5
    maxss xmm4, xmm5
    mulss xmm4, [f_255]
    cvtss2si eax, xmm4
    cmp al, [rbx]
    jbe 4f
    mov [rbx], al
4:  inc rbx
    inc r13d
    cmp r13d, LINES/2
    jl 3b
    inc r14d
    cmp r14d, LINES/2
    jl 2b
    mov rcx, [rbp+v5]
    mov r8, [rbp+v4]
    done
.section .rodata
.balign 16
f_absolute: .long 0x7fffffff, 0x7fffffff, 0x7fffffff, 0x7fffffff

# rdi: title bar: draws it again, without waiting for the next picture of the window
fn bar_again
    mov rbx, rdi
    mov r12, [rbx+B_OF]
    cmp dword ptr [rbx+B_WIDE], 0
    je 9f
    inv bar_height, r12
    test eax, eax
    jz 9f
    req [rbx+B_BARS+PIECE_SUB], 5
    call bar_draw
    req [rbx+B_BARS+PIECE_SUB], 4
9:  done

# ---- the pointer on it ----
# rdi: title bar, esi: which surface of it, edx: number of that
fn bar_enter
    xor eax, eax
    cmp [rdi+B_EDGES+PIECE_SURF], esi
    sete al
    mov [on_edges], rax
    mov [on_serial], edx
    mov qword ptr [on_shown], -1
    done
# rdi: title bar, esi, edx: where, with 8 bits behind the point
fn bar_motion
    mov rbx, rdi
    sar esi, 8
    sar edx, 8
    mov [on_x], esi
    mov [on_y], edx
    cmp qword ptr [on_edges], 0
    jne 1f
    call button_at
    call over_set
1:  call bar_edge
    call edge_show
    done
# eax: the button the pointer is on, rbx: title bar
leaf over_set
    cmp [rbx+B_OVER], eax
    je 1f
    mov [rbx+B_OVER], eax
    mov rdi, rbx
    jmp bar_again
1:  ret
# rdi: title bar
fn bar_leave
    mov rbx, rdi
    mov dword ptr [rbx+B_PRESSED], 0
    xor eax, eax
    call over_set
    done
# rbx: title bar → eax: which edges on_x, on_y stands for, as xdg_toplevel counts them: 1 top, 2 bottom, 4 left, 8 right
leaf bar_edge
    xor eax, eax
    cmp qword ptr [on_edges], 0
    je 9f
    mov esi, [on_x]
    mov edx, [on_y]
    mov r8d, [rbx+B_WIDE]
    add r8d, 2*EDGE
    mov r9d, [rbx+B_HIGH]
    add r9d, BAR_HIGH+2*EDGE
    # on the edges themselves
    mov ecx, EDGE
    call 5f
    test eax, eax
    jz 9f
    # and both of them near a corner
    mov ecx, CORNER
5:  cmp esi, ecx
    jge 1f
    or eax, 4
    jmp 2f
1:  mov edi, r8d
    sub edi, ecx
    cmp esi, edi
    jl 2f
    or eax, 8
2:  cmp edx, ecx
    jge 3f
    or eax, 1
    jmp 9f
3:  mov edi, r9d
    sub edi, ecx
    cmp edx, edi
    jl 9f
    or eax, 2
9:  ret

# rdi: title bar, esi: number, edx: time, ecx: which button of the mouse, r8d: whether it is down now
fn bar_button
    mov rbx, rdi
    mov r12, [rbx+B_OF]
    mov r13d, esi
    mov r14d, edx
    cmp ecx, LEFT
    jne 6f
    cmp qword ptr [on_edges], 0
    jne 5f
    test r8d, r8d
    jz 3f
    call button_at
    mov [rbx+B_PRESSED], eax
    test eax, eax
    jnz 2f
    # twice on the bar: as large as the screen, or back. Once: the window can be dragged.
    mov eax, [rbx+B_CLICKS]
    mov dword ptr [rbx+B_CLICKS], 1
    mov ecx, r14d
    sub ecx, [rbx+B_CLICKED]
    mov [rbx+B_CLICKED], r14d
    test eax, eax
    jz 1f
    cmp ecx, DOUBLE_CLICK
    jae 1f
    mov dword ptr [rbx+B_CLICKS], 0
    call larger
    done
1:  req [r12+S_TOP], 5, [x_seat], r13d
    done
2:  mov dword ptr [rbx+B_CLICKS], 0
    inv bar_again, rbx
    done
3:  # the button is up: that counts if it is still on the same one
    mov r15d, [rbx+B_PRESSED]
    mov dword ptr [rbx+B_PRESSED], 0
    inv bar_again, rbx
    test r15d, r15d
    jz 9f
    call button_at
    cmp eax, r15d
    jne 9f
    cmp eax, MAXIMIZE
    jb 31f
    ja 32f
    call larger
    done
31: req [r12+S_TOP], 13
    done
32: inv window_close, [r12+S_WIN]
9:  done
5:  test r8d, r8d
    jz 9b
    call bar_edge
    test eax, eax
    jz 9b
    req [r12+S_TOP], 6, [x_seat], r13d, eax
    done
6:  cmp ecx, RIGHT
    jne 9b
    test r8d, r8d
    jz 9b
    cmp qword ptr [on_edges], 0
    jne 9b
    req [r12+S_TOP], 4, [x_seat], r13d, [on_x], [on_y]
    done
# rbx: title bar, r12: surface
leaf larger
    cmp dword ptr [rbx+B_FIXED], 0
    jne 1f
    test dword ptr [r12+S_STATE], MAXIMIZED
    jnz 2f
    req [r12+S_TOP], 9
1:  ret
2:  req [r12+S_TOP], 10
    ret

# ---- the picture of the pointer there ----
.section .bss
.balign 8
hand: .skip 8                       # our surface for it
hand_view: .skip 8
.set H_ID, 0                        # a buffer, 0: not read yet, -1: there is none
.set H_SCALE, 4                     # what it was read for
.set H_X, 8                         # the point that points, in units
.set H_Y, 12
.set H_W, 16                        # its size, in units
.set H_H, 20
.set H_BYTES, 24
hands: .skip 11*H_BYTES
.section .rodata
strs hand_names, "default", "n-resize", "s-resize", "", "w-resize", "nw-resize", "sw-resize", "", "e-resize", "ne-resize", "se-resize"
strs hand_older, "left_ptr", "top_side", "bottom_side", "", "left_side", "top_left_corner", "bottom_left_corner", "", "right_side", "top_right_corner", "bottom_right_corner"
strs hand_oldest, "arrow", "sb_v_double_arrow", "sb_v_double_arrow", "", "sb_h_double_arrow", "size_fdiag", "size_bdiag", "", "sb_h_double_arrow", "size_bdiag", "size_fdiag"

# eax: edges, rbx: title bar
fn edge_show
    cmp [on_shown], rax
    je 9f
    mov [on_shown], rax
    mov r14d, eax
    imul eax, eax, H_BYTES
    lea r13, [hands+rax]
    mov r12, [rbx+B_OF]
    mov eax, [r12+S_SCALE]
    cmp [r13+H_SCALE], eax
    je 1f
    call hand_read
1:  mov eax, [r13+H_ID]
    cmp eax, 0
    jle 9f
    cmp dword ptr [hand], 0
    jne 2f
    inv wl_new, "offset wl_nobody", 0
    mov [hand], eax
    req [w_compositor], 0, eax
    inv wl_new, "offset wl_nobody", 0
    mov [hand_view], eax
    req [w_views], 1, eax, [hand]
2:  req [hand_view], 2, [r13+H_W], [r13+H_H]
    req [hand], 1, [r13+H_ID], 0, 0
    req [hand], 9, 0, 0, 0x7fffffff, 0x7fffffff
    req [hand], 6
    req [pointer_id], 0, [on_serial], [hand], [r13+H_X], [r13+H_Y]
    mov qword ptr [cur_ours], 1
9:  done
# r14d: edges, r12: surface, r13: where to
fn hand_read, 4
    cmp dword ptr [r13+H_ID], 0
    jle 1f
    req [r13+H_ID], 0
1:  mov dword ptr [r13+H_ID], -1
    mov eax, [r12+S_SCALE]
    mov [r13+H_SCALE], eax
    cmp qword ptr [cur_size], 0
    jne 2f
    call cursor_theme
2:  shl r14d, 4
    mov ebx, offset hand_names
    call 7f
    jnz 3f
    mov ebx, offset hand_older
    call 7f
    jnz 3f
    mov ebx, offset hand_oldest
    call 7f
    jz 9f
3:  # the picture closest in size
    mov r14, rax
    mov r15, rdx
    mov edi, [cur_size]
    mov esi, [r12+S_SCALE]
    call pixels_for
    inv cursor_best, r14, r15, rax
    jz 9f
    mov rbx, rax                    # its head
    mov edi, [rbx+16]
    mov esi, [rbx+20]
    call picture_new
    test rax, rax
    jz 9f
    mov [r13+H_ID], edx
    mov r15, rax
    mov rdi, rax
    lea rsi, [rbx+36]
    mov ecx, [rbx+16]
    imul ecx, [rbx+20]
    mov r14d, ecx
    rep movsd
    lea esi, [r14*4]
    mov rdi, r15
    call unmap
    inv wl_listen, [r13+H_ID], "offset wl_nobody", 0
    # in units: its size rounded up, the point to the nearest
    mov r14d, [r12+S_SCALE]
    mov ecx, [rbx+16]
    lea eax, [r14-1]
    call 6f
    mov [r13+H_W], eax
    mov ecx, [rbx+20]
    lea eax, [r14-1]
    call 6f
    mov [r13+H_H], eax
    mov ecx, [rbx+24]
    mov eax, r14d
    shr eax, 1
    call 6f
    mov [r13+H_X], eax
    mov ecx, [rbx+28]
    mov eax, r14d
    shr eax, 1
    call 6f
    mov [r13+H_Y], eax
9:  done
6:  imul ecx, ecx, 120
    add eax, ecx
    xor edx, edx
    div r14d
    ret
7:  # ebx: names → rax, rdx: the file of that pointer
    inv cursor_file, [cur_theme], [cur_theme+8], [rbx+r14], [rbx+r14+8]
    jnz 71f
    lit rdi, rsi, "Adwaita"
    inv cursor_file, , , [rbx+r14], [rbx+r14+8]
71: ret
