# The window's glass: the wallpaper blurred, bent along the rim and lit from the top left. With it the shadow around the window. Both are
# drawn once for each size of the window and lie under everything else.
.include "macros.inc"
.include "ui.inc"

.set WORK, 480                      # the wallpaper is worked on at this width: nothing finer survives the blur
.set MOST_HIGH, 960
.set MOST_WIDE, 16384
.set GRAIN, 128
.set LOOK, 1                        # to be raised when anything here draws differently: what is kept is drawn anew then
.set HEAD, 4096
.set MOST_KEPT, 40 << 20

.section .bss
.balign 16
.globl ground, wall, ground_key
wall: .skip 8                       # the wallpaper: width, height, pixels; 0 while there is none
wall_state: .skip 16                # what it was made from
wall_asked: .skip 8
wall_path: .skip 16
ground: .skip 8                     # what lies under everything
ground_bytes: .skip 8
.balign 16
ground_key: .skip 48                # what it was drawn for
new_key: .skip 48
fields_key: .skip 32
.globl glass_due
glass_due: .skip 8                  # when the finished pane goes into the cache, 0 if it need not
.balign 16
f_deep: .skip 8                     # the wallpaper much blurred: four numbers for each of its pixels
f_shallow: .skip 8                  # a little blurred
f_words: .skip 8                    # the first one with everything done to it, in 64ths
f_rim: .skip 8                      # and the second one
g_w: .skip 4                        # its size
g_h: .skip 4
.balign 16
g_inv: .skip 16                     # how much of the glass is seen through the wash, four times
g_wash: .skip 16                    # the wash with the rest
g_line: .skip WORK*8+16
g_bent: .skip WORK*8+16
g_cols: .skip MOST_WIDE*4           # for each column of the window: the pixel left of it
g_parts: .skip MOST_WIDE*8          # and how far it is on the way to the next one, four times
.set MOST_RIM, 512
b_cols: .skip 2*MOST_RIM*4          # the same where the glass is bent, for the columns at the left and at the right edge
b_parts: .skip 2*MOST_RIM*8
b_mix: .skip 2*MOST_RIM*16          # and how much of the bent picture there is, and of the light: four times each
r_mix: .skip 16                     # the same for a row
g_cap: .skip 16                     # nothing gets brighter or darker than this behind the wash
g_floor: .skip 16
grain: .skip GRAIN*GRAIN*2
grain_for: .skip 8
calm_dark: .skip 5120*4             # see `calm`, for each sixteenth
calm_light: .skip 5120*4
calm_made: .skip 8
.set CURVES, 1024
c_bend: .skip CURVES*4
c_light: .skip CURVES*4
c_mix: .skip CURVES*4
blur_copy: .skip MOST_HIGH*16
# of the window, for one pixel
r_lw2: .skip 4                      # half its width and height, in pixels of the design
r_lh2: .skip 4
r_scale: .skip 4                    # of the design in one of the screen
r_field: .skip 4                    # pixels of the wallpaper in one of the design
r_x0: .skip 4                       # where the wallpaper begins, in pixels of it
r_y0: .skip 4
r_step: .skip 4                     # pixels of it in one of the screen

.section .rodata
.balign 16
v_grey: .float 0.11, 0.59, 0.3, 0
v_125: .float 1.25, 1.25, 1.25, 0
v_255: .float 255, 255, 255, 255
v_abs: .long 0x7fffffff, 0x7fffffff, 0x7fffffff, 0x7fffffff
v_64: .float 64, 64, 64, 0
.balign 4
k_half: .float 0.5
k_one: .float 1
k_16: .float 16
k_i16: .float 0.0625
k_118: .float 1.18
k_130: .float 130
k_110: .float 110
k_255: .float 255
k_rim: .float 30
k_irim: .float 34.1                 # 1023 / 30
k_78: .float 78                     # 30 * 2.6
k_7: .float 7
k_13: .float 1.3
k_20: .float 20
k_62: .float 62
k_26: .float 26
k_diag: .float -0.70710678
k_120: .float 120
k_i1023: .float 0.000977517106
k_i5115: .float 0.00390625          # 2 / 511.5 * …, see `grain`
k_32k: .float 32767

# ---- the wallpaper ----
# Finds out which one it is, and takes it from the cache, or has it read
fn wallpaper_look, 2
    lit rdi, rsi, "org.gnome.desktop.background"
    call settings
    mov r12, rax
    mov r13, rdx
    cmp dword ptr [dark], 0
    je 1f
    lit rdx, rcx, "picture-uri-dark"
    inv setting, r12, r13
    test rdx, rdx
    jnz 2f
1:  lit rdx, rcx, "picture-uri"
    inv setting, r12, r13
2:  mov rbx, rax
    mov r14, rdx
    test r14, r14
    jz 8f
    if_starts rbx, r14, "file://", 3f
    jmp 4f
3:  add rbx, 7
    sub r14, 7
4:  inv unescape_uri, rbx, r14
    mov rbx, rax
    mov r14, rdx
    call state_begin
    inv sb_str, rbx, r14
    mov dil, 32
    call sb_char
    inv state_file, rbx, r14
    call sb_end
    mov r12, rax
    mov r13, rdx
    inv str_eq, r12, r13, [wall_state], [wall_state+8]
    jyes 9f                         # still the same
    ststr wall_state, r12, r13
    ststr wall_path, rbx, r14
    lit rdi, rsi, "wallpaper"
    inv kept_read, , , r12, r13
    test rax, rax
    jz 5f
    cmp rdx, 12
    jb 5f
    mov ecx, [rax]
    cmp ecx, WORK
    ja 5f
    mov esi, [rax+4]
    cmp esi, MOST_HIGH
    ja 5f
    imul ecx, esi
    lea rcx, [rcx*4+8]
    cmp rcx, rdx
    ja 5f
    mov [wall], rax
    done
5:  cmp qword ptr [wall_asked], 0
    jne 9f
    mov qword ptr [wall_asked], 1
    xor ecx, ecx
    inv start_task, "offset run_wallpaper", 0, "offset wallpaper_done"
    jnz 9f
    mov qword ptr [wall_asked], 0
9:  done
8:  mov qword ptr [wall], 0
    mov qword ptr [wall_state+8], 0
    done
# rdi, rsi: `a%20b` → rax, rdx: `a b`
fn unescape_uri
    mov r12, rdi
    lea r13, [rdi+rsi]
    call sb_begin
1:  cmp r12, r13
    jae 9f
    movzx ebx, byte ptr [r12]
    inc r12
    cmp ebx, '%'
    jne 3f
    lea rax, [r12+2]
    cmp rax, r13
    ja 3f
    movzx eax, byte ptr [r12]
    call 5f
    js 3f
    mov r14d, eax
    movzx eax, byte ptr [r12+1]
    call 5f
    js 3f
    shl r14d, 4
    lea ebx, [r14+rax]
    add r12, 2
3:  mov dil, bl
    call sb_char
    jmp 1b
9:  call sb_end
    done
5:  # a digit of 16 → eax, below 0 if it is none
    sub eax, '0'
    cmp eax, 9
    jbe 6f
    add eax, '0'
    or eax, 32
    sub eax, 'a'
    cmp eax, 5
    ja 7f
    add eax, 10
6:  test eax, eax
    ret
7:  mov eax, -1
    test eax, eax
    ret
fn run_wallpaper
    inv picture_begin, [wall_path], [wall_path+8], 100, WORK
    inv picture_end, rax, 100
    jz 9f
    mov rbx, rax
    mov r12d, [rbx]
    cmp r12d, WORK
    ja 9f
    mov r13d, [rbx+4]
    cmp r13d, MOST_HIGH
    ja 9f
    imul r12d, r13d
    lea r9, [r12*4+8]
    lit rdi, rsi, "wallpaper"
    inv kept_write, , , [wall_state], [wall_state+8], rbx
    mov rax, rbx
    test rax, rax
    done
9:  no
fn wallpaper_done
    mov rbx, rdi
    mov qword ptr [wall_asked], 0
    mov rax, [rbx+JOB_RESULT]
    test rax, rax
    jz 1f
    mov [wall], rax                 # (its memory stays)
    call damage_all
    done
1:  inv region_free, rbx
    done

# ---- what lies under everything ----
fn draw_ground
    # still the right one?
    mov eax, [fb_w]
    mov [new_key], eax
    mov eax, [fb_h]
    mov [new_key+4], eax
    mov eax, [screen_scale]
    mov [new_key+8], eax
    mov eax, [win_margin]
    mov [new_key+12], eax
    mov eax, [win_corner]
    mov [new_key+16], eax
    mov eax, [pref_glass]
    mov [new_key+20], eax
    mov eax, [pal+P_WINDOW]
    mov [new_key+24], eax
    mov eax, [dark]
    mov [new_key+28], eax
    mov rax, [wall]
    mov [new_key+32], rax
    mov esi, offset new_key
    mov edi, offset ground_key
    mov ecx, 40
    repe cmpsb
    je 1f
    call make_ground
1:  # the part that has to be drawn again
    mov r12d, [clip+4]
    mov r14d, [clip+8]
    sub r14d, [clip]
    jle 9f
2:  cmp r12d, [clip+12]
    jge 9f
    mov eax, r12d
    imul eax, [fb_w]
    add eax, [clip]
    shl rax, 2
    mov rsi, [ground]
    add rsi, rax
    mov rdi, [fb]
    add rdi, rax
    mov ecx, r14d
    rep movsd
    inc r12d
    jmp 2b
9:  done
fn make_ground, 8
    mov esi, offset new_key
    mov edi, offset ground_key
    mov ecx, 48
    rep movsb
    mov qword ptr [glass_due], 0
    call pane_kept
    jyes 9f
    mov eax, [fb_w]
    imul eax, [fb_h]
    shl rax, 2
    cmp rax, [ground_bytes]
    je 1f
    mov rbx, rax
    cmp qword ptr [ground], 0
    je 11f
    inv unmap, [ground], [ground_bytes]
11: mov [ground_bytes], rbx
    mov rdi, rbx
    call map_private
    mov [ground], rax
    jmp 2f
1:  mov rdi, [ground]
    mov rcx, rax
    shr rcx, 2
    xor eax, eax
    rep stosd
2:  mov rax, [fb]
    mov [rbp+v0], rax
    movups xmm0, [clip]
    movups [rbp+v2], xmm0
    mov rax, [ground]
    mov [fb], rax
    mov dword ptr [clip], 0
    mov dword ptr [clip+4], 0
    mov eax, [fb_w]
    mov [clip+8], eax
    mov eax, [fb_h]
    mov [clip+12], eax
    mov eax, [in_x]
    mov ecx, [in_y]
    mov edx, [in_w]
    mov esi, [in_h]
    at eax, ecx, edx, esi
    cmp dword ptr [win_corner], 0
    je 3f
    # The shadow, only where the window does not cover it: above and below, up to where its corners end, and at both sides
    call box_dev
    mov r12d, edi
    mov r13d, edx
    mov r14d, esi
    mov r15d, ecx
    mov eax, [win_corner]
    call dev
    inc eax
    add r14d, eax
    sub r15d, eax
    mov [clip+12], r14d
    call 7f
    mov [clip+4], r15d
    mov eax, [fb_h]
    mov [clip+12], eax
    call 7f
    mov [clip+4], r14d
    mov [clip+12], r15d
    mov [clip+8], r12d
    call 7f
    mov [clip], r13d
    mov eax, [fb_w]
    mov [clip+8], eax
    call 7f
    mov dword ptr [clip], 0
    mov dword ptr [clip+4], 0
    mov eax, [fb_h]
    mov [clip+12], eax
3:  mov edi, [pal+P_WINDOW]
    cmp dword ptr [pref_glass], 0
    jne 5f
    # until the wallpaper is there, or without one, the window is plain
    or edi, 0xff000000
    cmp qword ptr [wall], 0
    je 5f
    call make_pane
    call ticks
    add rax, 400                    # (not while the window is pulled larger)
    mov [glass_due], rax
    jmp 6f
5:  mov esi, [win_corner]
    call box_fill
6:  mov rax, [rbp+v0]
    mov [fb], rax
    movups xmm0, [rbp+v2]
    movups [clip], xmm0
9:  done
7:  mov edi, 0x73000000
    mov esi, [win_corner]
    mov edx, SHADOW
    mov ecx, 3*U
    sub rsp, 8
    call box_shadow
    add rsp, 8
    ret

# The pane takes longer than everything else that is drawn, and is mostly the one of the last time: it is kept in the cache.
# → rax, rdx: what `ground` is drawn for
fn pane_state
    call sb_begin
    say_ "glass "
    inv sb_num, LOOK
    xor ebx, ebx
1:  mov dil, 32
    call sb_char
    mov edi, [ground_key+rbx*4]
    call sb_num
    inc ebx
    cmp ebx, 8
    jb 1b
    mov dil, 32
    call sb_char
    inv sb_str, [wall_state], [wall_state+8]
    call sb_end
    done
# → rax, rdx: its file
fn pane_path
    lit rdx, rcx, "glass"
    inv join, [own_cache], [own_cache+8]
    done
# Takes it from there → yes if it was there
fn pane_kept, 2
    cmp dword ptr [pref_glass], 0
    jne 9f
    cmp qword ptr [wall], 0
    je 9f
    call pane_path
    inv sys_open, rax, , 0, 0
    js 9f
    mov rbx, rax
    mov edi, HEAD
    call alloc
    mov r12, rax
    inv sys_read, rbx, r12, HEAD
    cmp rax, HEAD
    jne 8f
    call pane_state
    cmp rdx, HEAD-1
    ja 8f
    cmp byte ptr [r12+rdx], 0
    jne 8f
    mov rsi, r12
    mov rdi, rax
    mov rcx, rdx
    repe cmpsb
    jne 8f
    mov r13d, [fb_w]
    imul r13d, [fb_h]
    shl r13, 2
    # (all of it has to be there)
    xor esi, esi
    mov rdi, rbx
    mov edx, 2
    sys 8                           # lseek
    lea rcx, [r13+HEAD]
    cmp rax, rcx
    jne 8f
    xor edi, edi
    mov rsi, r13
    mov edx, 3
    mov r10d, 2                     # private: what is written to it stays here
    mov r8, rbx
    mov r9d, HEAD
    sys 9                           # mmap
    cmp rax, -4096
    ja 8f
    mov r12, rax
    inv sys_close, rbx
    cmp qword ptr [ground], 0
    je 1f
    inv unmap, [ground], [ground_bytes]
1:  mov [ground], r12
    mov [ground_bytes], r13
    yes
8:  inv sys_close, rbx
9:  no
# Puts it there
.globl pane_keep
fn pane_keep, 4
    mov qword ptr [glass_due], 0
    cmp qword ptr [ground_bytes], MOST_KEPT
    ja 9f
    call pane_state
    cmp rdx, HEAD-1
    ja 9f
    mov r12, rax
    mov r13, rdx
    mov edi, HEAD
    call alloc
    mov rbx, rax
    mov rdi, rax
    mov rsi, r12
    mov rcx, r13
    rep movsb
    call pane_path
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    call sb_begin
    inv sb_str, [rbp+v0], [rbp+v1]
    mov dil, '.'
    call sb_char
    call getpid
    inv sb_num, rax
    call sb_end
    mov [rbp+v2], rax
    mov [rbp+v3], rdx
    inv sys_open, rax, , 0x80241, 0600
    js 9f
    mov r14, rax
    inv write_all, r14, rbx, HEAD
    jno 8f
    inv write_all, r14, [ground], [ground_bytes]
    jno 8f
    inv sys_close, r14
    inv rename_path, [rbp+v2], [rbp+v3], [rbp+v0], [rbp+v1]
    done
8:  inv sys_close, r14
    inv unlink_path, [rbp+v2], [rbp+v3]
9:  done

# ---- the pane ----
# Holds the extremes back so text stays readable on any wallpaper: a white one ends at a mid grey under dark glass, a black one likewise
# under light glass. What is on the right side already hardly changes.
fn calm_tables, 2
    cmp qword ptr [calm_made], 0
    jne 9f
    mov qword ptr [calm_made], 1
    xor ebx, ebx
1:  cvtsi2ss xmm0, ebx
    mulss xmm0, [k_i16]
    movss xmm1, [k_130]
    call 5f
    movss [calm_dark+rbx*4], xmm0
    cvtsi2ss xmm1, ebx
    mulss xmm1, [k_i16]
    movss xmm0, [k_255]
    subss xmm0, xmm1
    movss xmm1, [k_110]
    call 5f
    movss xmm1, [k_255]
    subss xmm1, xmm0
    movss [calm_light+rbx*4], xmm1
    inc ebx
    cmp ebx, 5120
    jb 1b
    # how the rim bends and shines
    xor ebx, ebx
2:  cvtsi2ss xmm0, ebx
    mulss xmm0, [k_i1023]           # 0 where the pane is flat, 1 at its very edge
    movss xmm1, xmm0
    mulss xmm1, xmm0
    mulss xmm1, [k_78]
    movss [c_bend+rbx*4], xmm1
    movss [rbp+v0], xmm0
    test ebx, ebx
    jz 3f
    movss xmm1, [k_7]
    call powf
    movss [c_light+rbx*4], xmm0
    movss xmm0, [rbp+v0]
    movss xmm1, [k_13]
    call powf
    movss [c_mix+rbx*4], xmm0
3:  inc ebx
    cmp ebx, CURVES
    jb 2b
9:  done
5:  # xmm0: c, xmm1: most → most * (1 - e^(-c / most))
    sub rsp, 24
    movss [rsp+8], xmm1
    divss xmm0, xmm1
    xorps xmm1, xmm1
    subss xmm1, xmm0
    movaps xmm0, xmm1
    call expf
    movss xmm1, [k_one]
    subss xmm1, xmm0
    movss xmm0, [rsp+8]
    mulss xmm0, xmm1
    add rsp, 24
    ret

# From -0.5 to 1.5, without a visible pattern: turns the bands of a dark blur into fine grain. In 64ths, as much of it as the wash lets
# through, with what is lost when they are cut off at the end.
fn make_grain
    movss xmm5, [g_inv]
    movss xmm6, [k_one]
    subss xmm6, xmm5
    mulss xmm6, [v_64]
    mulss xmm6, [k_half]
    xor r12d, r12d
    mov edi, offset grain
1:  xor r13d, r13d
2:  imul eax, r13d, 374761393
    imul ecx, r12d, 668265263
    add eax, ecx
    mov ecx, eax
    shr ecx, 13
    xor eax, ecx
    imul eax, eax, 1274126177
    mov ecx, eax
    shr ecx, 16
    xor eax, ecx
    and eax, 1023
    cvtsi2ss xmm0, eax
    mulss xmm0, [g_511]
    subss xmm0, [k_half]
    mulss xmm0, [v_64]
    mulss xmm0, xmm5
    addss xmm0, xmm6
    cvtss2si eax, xmm0
    stosw
    inc r13d
    cmp r13d, GRAIN
    jb 2b
    inc r12d
    cmp r12d, GRAIN
    jb 1b
    done
.section .rodata
.balign 4
g_511: .float 0.00195503421         # 1 / 511.5

# The wallpaper blurred as much as a window needs that shows ecx pixels of its width
fn make_fields, 4
    mov eax, ecx
    xor edx, edx
    mov esi, 46
    div esi
    mov r12d, eax
    test eax, eax
    jnz 1f
    inc r12d
1:  mov eax, ecx
    xor edx, edx
    mov esi, 180
    div esi
    mov r13d, eax
    test eax, eax
    jnz 2f
    inc r13d
2:  mov rbx, [wall]
    # done before?
    mov eax, [pal+P_WINDOW]
    cmp [fields_key], rbx
    jne 3f
    cmp [fields_key+8], r12d
    jne 3f
    cmp [fields_key+12], r13d
    jne 3f
    cmp [fields_key+16], eax
    jne 3f
    mov eax, [dark]
    cmp [fields_key+20], eax
    je 9f
3:  mov [fields_key], rbx
    mov [fields_key+8], r12d
    mov [fields_key+12], r13d
    mov eax, [pal+P_WINDOW]
    mov [fields_key+16], eax
    mov eax, [dark]
    mov [fields_key+20], eax
    mov eax, [rbx]
    mov [g_w], eax
    mov eax, [rbx+4]
    mov [g_h], eax
    cmp qword ptr [f_deep], 0
    jne 4f
    mov edi, WORK*MOST_HIGH*16
    call map_private
    mov [f_deep], rax
    mov edi, WORK*MOST_HIGH*16
    call map_private
    mov [f_shallow], rax
    mov edi, WORK*MOST_HIGH*8
    call map_private
    mov [f_words], rax
    mov edi, WORK*MOST_HIGH*8
    call map_private
    mov [f_rim], rax
4:  call calm_tables
    # the wash
    movd xmm0, dword ptr [pal+P_WINDOW]
    xorps xmm7, xmm7
    punpcklbw xmm0, xmm7
    punpcklwd xmm0, xmm7
    cvtdq2ps xmm0, xmm0             # blue, green, red, opacity
    movaps xmm1, xmm0
    shufps xmm1, xmm1, 0xff
    divps xmm1, [v_255]
    mulps xmm0, xmm1
    movaps [g_wash], xmm0
    mov dword ptr [g_wash+12], 0
    movss xmm0, [k_one]
    shufps xmm0, xmm0, 0
    subps xmm0, xmm1
    movaps [g_inv], xmm0
    movaps xmm1, [v_255]
    mulps xmm1, xmm0
    addps xmm1, [g_wash]
    mulps xmm1, [v_64]
    cvtps2dq xmm1, xmm1
    packssdw xmm1, xmm1
    movdqa [g_cap], xmm1
    movaps xmm1, [g_wash]
    mulps xmm1, [v_64]
    cvtps2dq xmm1, xmm1
    packssdw xmm1, xmm1
    movdqa [g_floor], xmm1
    call make_grain
    # the pixels as numbers
    mov ecx, [g_w]
    imul ecx, [g_h]
    lea rsi, [rbx+8]
    mov rdi, [f_deep]
    mov rdx, [f_shallow]
    xorps xmm7, xmm7
5:  movd xmm0, dword ptr [rsi]
    punpcklbw xmm0, xmm7
    punpcklwd xmm0, xmm7
    cvtdq2ps xmm0, xmm0
    movaps [rdi], xmm0
    movaps [rdx], xmm0
    add rsi, 4
    add rdi, 16
    add rdx, 16
    dec ecx
    jnz 5b
    inv blur_field, [f_deep], r12
    inv blur_field, [f_shallow], r13
    # calmed
    mov r14d, offset calm_light
    mov eax, offset calm_dark
    cmp dword ptr [dark], 0
    cmovne r14d, eax
    mov r15d, [g_w]
    imul r15d, [g_h]
    mov rsi, [f_deep]
    mov rdi, [f_words]
    movss xmm5, [k_16]
    shufps xmm5, xmm5, 0
    mov ecx, r15d
6:  movaps xmm0, [rsi]
    mulps xmm0, xmm5
    call 8f
    movaps [rsi], xmm0
    call through_wash
    mulps xmm0, [v_64]
    cvtps2dq xmm0, xmm0
    packssdw xmm0, xmm0
    movq [rdi], xmm0
    add rsi, 16
    add rdi, 8
    dec ecx
    jnz 6b
    # and a little brighter where the rim gathers the light
    mov rsi, [f_shallow]
    mov rdi, [f_rim]
    movss xmm5, [k_16]
    mulss xmm5, [k_118]
    shufps xmm5, xmm5, 0
    mov ecx, r15d
7:  movaps xmm0, [rsi]
    mulps xmm0, xmm5
    call 8f
    movaps [rsi], xmm0
    call through_wash
    mulps xmm0, [v_64]
    cvtps2dq xmm0, xmm0
    packssdw xmm0, xmm0
    movq [rdi], xmm0
    add rsi, 16
    add rdi, 8
    dec ecx
    jnz 7b
9:  done
8:  # xmm0: colours in sixteenths → xmm0: calmed
    cvtps2dq xmm0, xmm0
    movd eax, xmm0
    psrldq xmm0, 4
    movd edx, xmm0
    psrldq xmm0, 4
    movd r8d, xmm0
    movss xmm0, [r14+rax*4]
    movss xmm1, [r14+rdx*4]
    unpcklps xmm0, xmm1
    movss xmm1, [r14+r8*4]
    movlhps xmm0, xmm1
    ret
# xmm0: a colour of the glass → xmm0: a little stronger, behind the wash. Changes xmm1 and xmm2.
leaf through_wash
    movaps xmm1, xmm0
    mulps xmm1, [v_grey]
    movaps xmm2, xmm1
    shufps xmm2, xmm2, 0x55
    addss xmm2, xmm1
    movhlps xmm1, xmm1
    addss xmm2, xmm1
    shufps xmm2, xmm2, 0            # as bright as it is
    subps xmm0, xmm2
    mulps xmm0, [v_125]
    addps xmm0, xmm2
    xorps xmm1, xmm1
    maxps xmm0, xmm1
    minps xmm0, [v_255]
    mulps xmm0, [g_inv]
    addps xmm0, [g_wash]
    ret

# Three box blurs, which together come close to a Gaussian. rdi: field, rsi: radius
fn blur_field, 2
    mov r12, rdi
    mov r13, rsi
    mov r14d, 3
1:  xor ebx, ebx
2:  mov eax, ebx
    imul eax, [g_w]
    shl rax, 4
    lea rdi, [r12+rax]
    mov esi, 16
    mov edx, [g_w]
    mov ecx, r13d
    call blur_line
    inc ebx
    cmp ebx, [g_h]
    jb 2b
    xor ebx, ebx
3:  mov eax, ebx
    shl rax, 4
    lea rdi, [r12+rax]
    mov esi, [g_w]
    shl esi, 4
    mov edx, [g_h]
    mov ecx, r13d
    call blur_line
    inc ebx
    cmp ebx, [g_w]
    jb 3b
    dec r14d
    jnz 1b
    done
# rdi: first, rsi: bytes to the next, edx: how many, ecx: radius
fn blur_line
    mov r12, rdi
    mov r13, rsi
    mov r14d, edx
    mov r15d, ecx
    xor ecx, ecx
    mov rax, rdi
1:  movaps xmm0, [rax]
    mov r8d, ecx
    shl r8d, 4
    movaps [blur_copy+r8], xmm0
    add rax, r13
    inc ecx
    cmp ecx, r14d
    jb 1b
    lea ebx, [r14-1]
    shl ebx, 4                      # the last one
    # the sum of those around the first
    xorps xmm1, xmm1
    mov ecx, r15d
    neg ecx
2:  mov eax, ecx
    shl eax, 4
    mov edx, 0
    cmovs eax, edx
    cmp eax, ebx
    cmovg eax, ebx
    addps xmm1, [blur_copy+rax]
    inc ecx
    cmp ecx, r15d
    jle 2b
    lea eax, [r15+r15+1]
    cvtsi2ss xmm0, eax
    movss xmm3, [k_one]
    divss xmm3, xmm0
    shufps xmm3, xmm3, 0
    mov ecx, r15d
    inc ecx
    shl ecx, 4                      # the one that comes in
    mov esi, r15d
    neg esi
    shl esi, 4                      # the one that goes
    xor edx, edx
3:  movaps xmm0, xmm1
    mulps xmm0, xmm3
    movaps [r12], xmm0
    add r12, r13
    mov eax, ecx
    cmp eax, ebx
    cmovg eax, ebx
    addps xmm1, [blur_copy+rax]
    mov eax, esi
    test eax, eax
    cmovs eax, edx
    subps xmm1, [blur_copy+rax]
    add ecx, 16
    add esi, 16
    dec r14d
    jnz 3b
    done

# Draws the pane into the box
fn make_pane, 16
    .set mp_x, v0
    .set mp_y, v1
    .set mp_w, v2
    .set mp_h, v3
    .set mp_rim, v4
    .set mp_saved, v5
    .set mp_r, v6
    call box_dev
    mov [rbp+mp_x], rdi
    mov [rbp+mp_y], rsi
    sub edx, edi
    jle 99f
    sub ecx, esi
    jle 99f
    cmp edx, MOST_WIDE
    ja 99f
    mov [rbp+mp_w], rdx
    mov [rbp+mp_h], rcx
    # the part of the picture a window of this shape shows, with the picture filling it
    mov rbx, [wall]
    cvtsi2ss xmm0, dword ptr [rbx]
    cvtsi2ss xmm1, edx
    divss xmm0, xmm1
    cvtsi2ss xmm2, dword ptr [rbx+4]
    cvtsi2ss xmm3, ecx
    divss xmm2, xmm3
    minss xmm0, xmm2
    movss [r_step], xmm0
    mulss xmm1, xmm0
    mulss xmm3, xmm0
    cvtsi2ss xmm2, dword ptr [rbx]
    subss xmm2, xmm1
    mulss xmm2, [k_half]
    movss [r_x0], xmm2
    cvtsi2ss xmm2, dword ptr [rbx+4]
    subss xmm2, xmm3
    mulss xmm2, [k_half]
    movss [r_y0], xmm2
    movss xmm2, [k_120]
    cvtsi2ss xmm3, dword ptr [screen_scale]
    divss xmm2, xmm3
    movss [r_scale], xmm2
    divss xmm0, xmm2
    movss [r_field], xmm0
    mulss xmm2, [k_half]
    cvtsi2ss xmm3, dword ptr [rbp+mp_w]
    mulss xmm3, xmm2
    movss [r_lw2], xmm3
    cvtsi2ss xmm3, dword ptr [rbp+mp_h]
    mulss xmm3, xmm2
    movss [r_lh2], xmm3
    cvttss2si ecx, xmm1
    call make_fields
    mov eax, 30*U
    call dev
    inc eax
    cmp eax, MOST_RIM
    ja 99f
    mov [rbp+mp_rim], rax
    # what is under its round corners is needed again at the end
    mov esi, [win_corner]
    call units_float
    cvttss2si eax, xmm0
    test eax, eax
    jz 1f
    inc eax
1:  mov [rbp+mp_r], rax
    call heap_mark
    mov [rbp+mp_saved], rax
    mov eax, [rbp+mp_r]
    imul eax, eax
    shl eax, 4
    lea rdi, [rax+16]
    call alloc
    mov rdi, rax
    xor ecx, ecx
    call 80f
    # where each column is on the wallpaper
    xor ebx, ebx
2:  cvtsi2ss xmm0, ebx
    call 70f
    mulss xmm0, [r_step]
    addss xmm0, [r_x0]
    subss xmm0, [k_half]
    mov eax, [g_w]
    call 75f
    mov [g_cols+rbx*4], eax
    mulss xmm0, [k_32k]
    cvttss2si eax, xmm0
    movd xmm1, eax
    pshuflw xmm1, xmm1, 0
    movq [g_parts+rbx*8], xmm1
    inc ebx
    cmp ebx, [rbp+mp_w]
    jb 2b
    # and where the bend takes those at the edges, with the light on them
    xor ebx, ebx
21: mov eax, ebx
    call rim_depth
    movss xmm1, [c_bend+rax*4]
    mulss xmm1, [r_field]
    movss [rbp+v7], xmm1
    lea r13d, [rax]
    # at the left
    cvtsi2ss xmm0, ebx
    call 70f
    mulss xmm0, [r_step]
    addss xmm0, [r_x0]
    subss xmm0, [k_half]
    addss xmm0, [rbp+v7]
    mov r14d, ebx
    movss xmm2, [k_lit]
    call 76f
    # at the right, its last column first
    mov eax, [rbp+mp_w]
    dec eax
    sub eax, ebx
    cvtsi2ss xmm0, eax
    call 70f
    mulss xmm0, [r_step]
    addss xmm0, [r_x0]
    subss xmm0, [k_half]
    subss xmm0, [rbp+v7]
    lea r14d, [rbx+MOST_RIM]
    movss xmm2, [k_unlit]
    call 76f
    inc ebx
    cmp ebx, [rbp+mp_rim]
    jb 21b
    # ---- the rows ----
    xor r12d, r12d
3:  mov eax, [rbp+mp_y]
    add eax, r12d
    imul eax, [fb_w]
    add eax, [rbp+mp_x]
    mov r13, [fb]
    lea r13, [r13+rax*4]
    mov r15d, [rbp+mp_w]
    sub r15d, [rbp+mp_rim]          # from here on it bends again
    mov eax, [rbp+mp_w]
    mov ecx, [rbp+mp_h]
    cmp eax, ecx
    cmova eax, ecx
    mov ecx, [rbp+mp_rim]
    add ecx, ecx
    cmp eax, ecx
    jle 47f                         # (nothing but rim)
    # this row of the wallpaper
    cvtsi2ss xmm0, r12d
    call 70f
    mulss xmm0, [r_step]
    addss xmm0, [r_y0]
    subss xmm0, [k_half]
    movss [rbp+v8], xmm0
    mov rsi, [f_words]
    mov edi, offset g_line
    call line_at
    mov eax, r12d
    mov ecx, [rbp+mp_h]
    dec ecx
    sub ecx, r12d
    cmp eax, [rbp+mp_rim]
    jb 41f                          # at the top
    cmp ecx, [rbp+mp_rim]
    jb 42f                          # at the bottom
    # one in between: bent at both ends
    movss xmm0, [rbp+v8]
    mov rsi, [f_rim]
    mov edi, offset g_bent
    call line_at
    mov edi, r12d
    xor esi, esi
    mov edx, [rbp+mp_rim]
    mov rcx, r13
    call rim_left
    mov edi, r12d
    mov esi, [rbp+mp_rim]
    mov edx, r15d
    mov rcx, r13
    call flat_row
    mov edi, r12d
    mov esi, r15d
    mov edx, [rbp+mp_w]
    mov rcx, r13
    call rim_right
    jmp 6f
41: call rim_depth
    movss xmm3, [k_lit]
    movss xmm1, [c_bend+rax*4]
    mulss xmm1, [r_field]
    jmp 43f
42: mov eax, ecx
    call rim_depth
    movss xmm3, [k_unlit]
    xorps xmm1, xmm1
    subss xmm1, [c_bend+rax*4]
    mulss xmm1, [r_field]
43: movss xmm2, xmm3
    movss [rbp+v7], xmm1
    mov edi, offset r_mix
    call mix_at
    movss xmm0, [rbp+v8]
    addss xmm0, [rbp+v7]
    mov rsi, [f_rim]
    mov edi, offset g_bent
    call line_at
    mov edi, r12d
    mov esi, [rbp+mp_rim]
    mov edx, r15d
    mov rcx, r13
    call rim_row
    # the corners of it
    xor ebx, ebx
    mov r14d, [rbp+mp_rim]
    call 49f
    mov ebx, r15d
    jmp 48f
47: xor ebx, ebx
48: mov r14d, [rbp+mp_w]
    call 49f
6:  inc r12d
    cmp r12d, [rbp+mp_h]
    jb 3b
    # ---- its corners are round ----
    mov rdi, [rbp+mp_saved]
    mov ecx, 1
    call 80f
    mov rdi, [rbp+mp_saved]
    call heap_release
99: done
49: # one by one: columns ebx to r14d
    cmp ebx, r14d
    jge 491f
    mov edi, ebx
    mov esi, r12d
    call rim_pixel
    mov [r13+rbx*4], eax
    inc ebx
    jmp 49b
491: ret
76: # one of the columns at the edges. xmm0: where it is on the wallpaper, r14d: its place in the tables, r13d: the curve, xmm2: the light
    movss [rbp+v9], xmm0
    mov eax, r13d
    mov edi, r14d
    shl edi, 4
    add edi, offset b_mix
    call mix_at
    movss xmm0, [rbp+v9]
    mov eax, [g_w]
    call 75f
    mov [b_cols+r14*4], eax
    mulss xmm0, [k_32k]
    cvttss2si eax, xmm0
    movd xmm1, eax
    pshuflw xmm1, xmm1, 0
    movq [b_parts+r14*8], xmm1
    ret
70: # xmm0: a pixel → its middle
    addss xmm0, [k_half]
    ret
75: # xmm0: where it is, eax: how many there are → eax: the pixel left of that, xmm0: how far it is on the way to the next
    xorps xmm1, xmm1
    maxss xmm0, xmm1
    lea ecx, [rax-1]
    cvtsi2ss xmm1, ecx
    minss xmm0, xmm1
    cvttss2si edx, xmm0
    sub ecx, 1
    mov eax, 0
    cmovs ecx, eax
    cmp edx, ecx
    cmovg edx, ecx
    cvtsi2ss xmm1, edx
    subss xmm0, xmm1
    mov eax, edx
    ret
80: # rdi: room for four corners, ecx: 0 to save what is there, 1 to bring it back where the pane does not cover it
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r15d, ecx
    xor ebx, ebx                    # corner
81: xor r12d, r12d                  # row
82: cmp r12d, [rbp+mp_r]
    jge 88f
    xor r13d, r13d                  # column
83: cmp r13d, [rbp+mp_r]
    jge 87f
    mov eax, r12d
    test ebx, 2
    jz 84f
    mov eax, [rbp+mp_h]
    dec eax
    sub eax, r12d
84: add eax, [rbp+mp_y]
    imul eax, [fb_w]
    add eax, [rbp+mp_x]
    mov ecx, r13d
    test ebx, 1
    jz 85f
    mov ecx, [rbp+mp_w]
    dec ecx
    sub ecx, r13d
85: add eax, ecx
    mov rsi, [fb]
    lea rsi, [rsi+rax*4]
    test r15d, r15d
    jnz 86f
    mov eax, [rsi]
    stosd
    inc r13d
    jmp 83b
86: # how much of the pixel is inside
    push rsi
    mov esi, [win_corner]
    call units_float
    pop rsi
    cvtsi2ss xmm1, r13d
    addss xmm1, [k_half]
    movss xmm2, xmm0
    subss xmm2, xmm1
    cvtsi2ss xmm1, r12d
    addss xmm1, [k_half]
    movss xmm3, xmm0
    subss xmm3, xmm1
    xorps xmm4, xmm4
    maxss xmm2, xmm4
    maxss xmm3, xmm4
    mulss xmm2, xmm2
    mulss xmm3, xmm3
    addss xmm2, xmm3
    sqrtss xmm2, xmm2
    addss xmm0, [k_half]
    subss xmm0, xmm2
    maxss xmm0, xmm4
    minss xmm0, [k_one]
    movss xmm5, [k_one]
    subss xmm5, xmm0
    shufps xmm0, xmm0, 0
    shufps xmm5, xmm5, 0
    movd xmm1, dword ptr [rsi]
    movd xmm2, dword ptr [rdi]
    punpcklbw xmm1, xmm4
    punpcklwd xmm1, xmm4
    cvtdq2ps xmm1, xmm1
    punpcklbw xmm2, xmm4
    punpcklwd xmm2, xmm4
    cvtdq2ps xmm2, xmm2
    mulps xmm1, xmm0
    mulps xmm2, xmm5
    addps xmm1, xmm2
    cvtps2dq xmm1, xmm1
    packssdw xmm1, xmm1
    packuswb xmm1, xmm1
    movd dword ptr [rsi], xmm1
    add rdi, 4
    inc r13d
    jmp 83b
87: inc r12d
    jmp 82b
88: inc ebx
    cmp ebx, 4
    jb 81b
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# eax: how many pixels lie between this one and the edge → eax: its place on the curves
leaf rim_depth
    cvtsi2ss xmm0, eax
    addss xmm0, [k_half]
    mulss xmm0, [r_scale]
    movss xmm1, [k_rim]
    subss xmm1, xmm0
    xorps xmm0, xmm0
    maxss xmm1, xmm0
    mulss xmm1, [k_irim]
    cvtss2si eax, xmm1
    cmp eax, CURVES-1
    jbe 1f
    mov eax, CURVES-1
1:  ret
# eax: a place on the curves, xmm2: how much light falls on that edge, rdi: where to: how much of the bent picture there is, and of the light
leaf mix_at
    movss xmm0, [c_mix+rax*4]
    mulss xmm0, [k_32k]
    cvtss2si ecx, xmm0
    mulss xmm2, [c_light+rax*4]
    mulss xmm2, [g_inv]
    mulss xmm2, [v_64]
    cvtss2si edx, xmm2
    movd xmm0, ecx
    pshuflw xmm0, xmm0, 0
    movd xmm1, edx
    pshuflw xmm1, xmm1, 0
    punpcklqdq xmm0, xmm1
    movdqa [rdi], xmm0
    ret
.section .rodata
.balign 4
k_lit: .float 63.840620             # 20 + 62 * 0.707: at the top and at the left
k_unlit: .float 38.384776           # 20 + 26 * 0.707

# A row of the wallpaper, between two of them. xmm0: which, rsi: field, rdi: where to
leaf line_at
    xorps xmm1, xmm1
    maxss xmm0, xmm1
    mov ecx, [g_h]
    dec ecx
    cvtsi2ss xmm1, ecx
    minss xmm0, xmm1
    cvttss2si eax, xmm0
    cvtsi2ss xmm1, eax
    subss xmm0, xmm1
    mulss xmm0, [k_32k]
    cvttss2si edx, xmm0
    movd xmm5, edx
    pshuflw xmm5, xmm5, 0
    punpcklqdq xmm5, xmm5
    lea edx, [rax+1]
    cmp edx, ecx
    cmovg edx, ecx
    imul eax, [g_w]
    imul edx, [g_w]
    lea rdx, [rsi+rdx*8]
    lea rsi, [rsi+rax*8]
    mov ecx, [g_w]
    xor eax, eax
1:  movdqu xmm0, [rsi+rax*8]
    movdqu xmm1, [rdx+rax*8]
    psubw xmm1, xmm0
    pmulhw xmm1, xmm5
    paddw xmm1, xmm1
    paddw xmm0, xmm1
    movdqu [rdi+rax*8], xmm0
    add eax, 2
    cmp eax, ecx
    jb 1b
    # (the last one twice)
    mov rax, [rdi+rcx*8-8]
    mov [rdi+rcx*8], rax
    ret

# Part of a row, from g_line. edi: row, esi, edx: columns from and to, rcx: the row in the picture
.macro grain_row
    and edi, GRAIN-1
    imul edi, edi, GRAIN*2
    add edi, offset grain
    pcmpeqd xmm6, xmm6
    pslld xmm6, 24
.endm
# to: the pixel between two of a line
.macro between to, other, line, cols, parts, at
    mov eax, [\cols+\at*4]
    movq \to, [\line+rax*8]
    movq \other, [\line+rax*8+8]
    psubw \other, \to
    movq xmm2, [\parts+\at*8]
    pmulhw \other, xmm2
    paddw \other, \other
    paddw \to, \other
.endm
.macro grained
    mov eax, esi
    and eax, GRAIN-1
    movzx eax, word ptr [rdi+rax*2]
    movd xmm3, eax
    pshuflw xmm3, xmm3, 0
    paddw xmm0, xmm3
    psraw xmm0, 6
    packuswb xmm0, xmm0
    por xmm0, xmm6
    movd dword ptr [rcx+rsi*4], xmm0
.endm
leaf flat_row
    grain_row
1:  cmp esi, edx
    jge 2f
    between xmm0, xmm1, g_line, g_cols, g_parts, rsi
    grained
    inc esi
    jmp 1b
2:  ret
# The same where it is bent: the bent row from g_bent. The first two at the upper and lower edge, with what r_mix says
.macro bent_with mix
    psubw xmm4, xmm0
    pmulhw xmm4, [\mix]
    paddw xmm4, xmm4
    paddw xmm0, xmm4
.endm
.macro held_back
    pminsw xmm0, xmm8
    pmaxsw xmm0, xmm9
.endm
leaf rim_row
    grain_row
    movdqa xmm8, [g_cap]
    movdqa xmm9, [g_floor]
    movdqa xmm7, [r_mix]
    movdqa xmm10, xmm7
    punpckhqdq xmm10, xmm10
1:  cmp esi, edx
    jge 2f
    between xmm0, xmm1, g_line, g_cols, g_parts, rsi
    between xmm4, xmm1, g_bent, g_cols, g_parts, rsi
    psubw xmm4, xmm0
    pmulhw xmm4, xmm7
    paddw xmm4, xmm4
    paddw xmm0, xmm4
    paddw xmm0, xmm10
    held_back
    grained
    inc esi
    jmp 1b
2:  ret
# At the left and at the right edge, with a place on the wallpaper and a mix for each column
.macro rim_columns
1:  cmp esi, edx
    jge 2f
    between xmm0, xmm1, g_line, g_cols, g_parts, rsi
    between xmm4, xmm1, g_bent, b_cols, b_parts, r8
    mov eax, r8d
    shl eax, 4
    bent_with b_mix+rax
    movq xmm4, [b_mix+rax+8]
    paddw xmm0, xmm4
    held_back
    grained
    inc esi
.endm
leaf rim_left
    grain_row
    movdqa xmm8, [g_cap]
    movdqa xmm9, [g_floor]
    mov r8d, esi
    rim_columns
    inc r8d
    jmp 1b
2:  ret
leaf rim_right
    grain_row
    movdqa xmm8, [g_cap]
    movdqa xmm9, [g_floor]
    mov r8d, edx
    sub r8d, esi
    add r8d, MOST_RIM-1
    rim_columns
    dec r8d
    jmp 1b
2:  ret

# A pixel of the rim. edi, esi: where in the window → eax
leaf rim_pixel
    push rbx
    mov ebx, esi
    # where it is, from the middle, in pixels of the design
    cvtsi2ss xmm0, edi
    addss xmm0, [k_half]
    cvtsi2ss xmm1, esi
    addss xmm1, [k_half]
    movss xmm8, xmm0
    mulss xmm8, [r_step]
    addss xmm8, [r_x0]
    subss xmm8, [k_half]            # on the wallpaper
    movss xmm9, xmm1
    mulss xmm9, [r_step]
    addss xmm9, [r_y0]
    subss xmm9, [k_half]
    mulss xmm0, [r_scale]
    mulss xmm1, [r_scale]
    subss xmm0, [r_lw2]
    subss xmm1, [r_lh2]
    # how deep inside it lies, and the direction of the nearest edge
    movss xmm2, xmm0
    andps xmm2, [v_abs]
    movss xmm3, xmm1
    andps xmm3, [v_abs]
    movss xmm6, [k_rim]             # (rounder than the window's corners, so the bend flows around them)
    minss xmm6, [r_lw2]
    minss xmm6, [r_lh2]
    subss xmm2, [r_lw2]
    addss xmm2, xmm6
    subss xmm3, [r_lh2]
    addss xmm3, xmm6
    xorps xmm7, xmm7
    # signs
    movmskps ecx, xmm0
    and ecx, 1
    movmskps edx, xmm1
    and edx, 1
    ucomiss xmm2, xmm7
    jbe 1f
    ucomiss xmm3, xmm7
    jbe 1f
    movss xmm4, xmm2
    mulss xmm4, xmm2
    movss xmm5, xmm3
    mulss xmm5, xmm3
    addss xmm4, xmm5
    sqrtss xmm4, xmm4
    movss xmm5, xmm6
    subss xmm5, xmm4                # depth
    maxss xmm5, xmm7
    divss xmm2, xmm4
    divss xmm3, xmm4
    jmp 3f
1:  ucomiss xmm2, xmm3
    jbe 2f
    movss xmm5, xmm6
    subss xmm5, xmm2
    movss xmm2, [k_one]
    xorps xmm3, xmm3
    jmp 3f
2:  movss xmm5, xmm6
    subss xmm5, xmm3
    movss xmm3, [k_one]
    xorps xmm2, xmm2
3:  test ecx, ecx
    jz 31f
    movss xmm4, xmm7
    subss xmm4, xmm2
    movss xmm2, xmm4
31: test edx, edx
    jz 32f
    movss xmm4, xmm7
    subss xmm4, xmm3
    movss xmm3, xmm4
32: # xmm2, xmm3: direction, xmm5: depth
    movss xmm10, xmm2
    movss xmm11, xmm3
    movss xmm4, [k_rim]
    subss xmm4, xmm5
    maxss xmm4, xmm7
    mulss xmm4, [k_irim]
    cvtss2si r9d, xmm4              # the curve
    mov eax, CURVES-1
    cmp r9d, eax
    cmova r9d, eax
    # the calm part
    movss xmm0, xmm8
    movss xmm1, xmm9
    mov r8, [f_deep]
    call sample
    test r9d, r9d
    jz 5f
    movaps xmm12, xmm0
    # the bent one
    movss xmm3, [c_bend+r9*4]
    mulss xmm3, [r_field]
    movss xmm0, xmm10
    mulss xmm0, xmm3
    mulss xmm3, xmm11
    movss xmm1, xmm9
    subss xmm1, xmm3
    movss xmm3, xmm8
    subss xmm3, xmm0
    movss xmm0, xmm3
    mov r8, [f_shallow]
    call sample
    subps xmm0, xmm12
    movss xmm1, [c_mix+r9*4]
    shufps xmm1, xmm1, 0
    mulps xmm0, xmm1
    addps xmm0, xmm12
    # Light falls from the top left; the far corner catches a little of it from inside.
    movss xmm1, xmm10
    addss xmm1, xmm11
    mulss xmm1, [k_diag]
    xorps xmm3, xmm3
    movss xmm2, xmm3
    subss xmm2, xmm1
    maxss xmm1, xmm3
    maxss xmm2, xmm3
    mulss xmm1, [k_62]
    mulss xmm2, [k_26]
    addss xmm1, xmm2
    addss xmm1, [k_20]
    mulss xmm1, [c_light+r9*4]
    shufps xmm1, xmm1, 0
    addps xmm0, xmm1
5:  call through_wash
    mulps xmm0, [v_64]
    cvtps2dq xmm0, xmm0
    and ebx, GRAIN-1
    imul ebx, ebx, GRAIN*2
    and edi, GRAIN-1
    movsx eax, word ptr [grain+rbx+rdi*2]
    movd xmm1, eax
    pshufd xmm1, xmm1, 0
    paddd xmm0, xmm1
    psrad xmm0, 6
    packssdw xmm0, xmm0
    packuswb xmm0, xmm0
    movd eax, xmm0
    or eax, 0xff000000
    pop rbx
    ret
# xmm0, xmm1: a place on the wallpaper, r8: field → xmm0: its colour there, between the pixels. Changes xmm1 to xmm7, eax, ecx, edx, rsi.
leaf sample
    xorps xmm4, xmm4
    maxss xmm0, xmm4
    maxss xmm1, xmm4
    mov ecx, [g_w]
    dec ecx
    cvtsi2ss xmm4, ecx
    minss xmm0, xmm4
    mov edx, [g_h]
    dec edx
    cvtsi2ss xmm4, edx
    minss xmm1, xmm4
    cvttss2si eax, xmm0
    cvtsi2ss xmm4, eax
    subss xmm0, xmm4
    cvttss2si esi, xmm1
    cvtsi2ss xmm4, esi
    subss xmm1, xmm4
    # to the next one, if there is one
    xor r10d, r10d
    cmp eax, ecx
    setl r10b
    shl r10d, 4
    xor r11d, r11d
    cmp esi, edx
    setl r11b
    imul r11d, [g_w]
    shl r11d, 4
    imul esi, [g_w]
    add eax, esi
    shl rax, 4
    add rax, r8
    shufps xmm0, xmm0, 0
    shufps xmm1, xmm1, 0
    movaps xmm2, [rax]
    movaps xmm3, [rax+r10]
    subps xmm3, xmm2
    mulps xmm3, xmm0
    addps xmm2, xmm3
    add rax, r11
    movaps xmm4, [rax]
    movaps xmm5, [rax+r10]
    subps xmm5, xmm4
    mulps xmm5, xmm0
    addps xmm4, xmm5
    subps xmm4, xmm2
    mulps xmm4, xmm1
    addps xmm2, xmm4
    movaps xmm0, xmm2
    ret
