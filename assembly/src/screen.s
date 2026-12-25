# The window on the screen: how large it is, the pictures it is drawn into, and which part of it has to be drawn again.
.include "macros.inc"
.include "ui.inc"
.include "wl.inc"

.set FULL_W, 1120                   # how large it is to begin with, with the margin around it
.set FULL_H, 740
.set LEAST_W, 720
.set LEAST_H, 540

.section .bss
.balign 16
.globl surface, toplevel, configured, frame_out, dirty, win_active
surface: .skip 8
xsurface: .skip 8
toplevel: .skip 8
viewport: .skip 8
buffers: .skip BUFFERS*B_BYTES
changed: .skip 16                   # what has changed since the display server got the last picture
dirty: .skip 8                      # there is something in it
frame_out: .skip 8                  # it has a picture that is not on the screen yet
configured: .skip 8                 # the size is known: the window can be shown
win_active: .skip 8                 # its keys go to the window
ask_w: .skip 4                      # what the display server wants
ask_h: .skip 4
ask_states: .skip 8                 # a bit for each state, see xdg_toplevel
free_w: .skip 4                     # how large it is when it is neither maximized nor at an edge of the screen; without the margin
free_h: .skip 4
sent_w: .skip 4                     # what was said last about its size
sent_h: .skip 4
sent_margin: .skip 4
whole_scale: .skip 4                # a scale without a fraction is told to the display server this way
.balign 8
frame_heap: .skip 8                 # the memory a frame is put together in
frame_at: .skip 8
kept_at: .skip 8
kept_end: .skip 8

.set FRAME_ROOM, 0x4000000

# ---- opening it ----
fn window_open
    inv wl_new, "offset wl_nobody", 0
    mov [surface], eax
    req [w_compositor], 0, eax
    inv wl_listen, "[surface]", "offset surface_says", 0
    inv wl_new, "offset xsurface_says", 0
    mov [xsurface], eax
    req [w_base], 2, eax, [surface]
    inv wl_new, "offset toplevel_says", 0
    mov [toplevel], eax
    req [xsurface], 1, eax
    req_begin [toplevel], 2
    lit rdi, rsi, "App Manager"
    call wl_text
    req_end
    req_begin [toplevel], 3
    lit rdi, rsi, "app-manager-asm"
    call wl_text
    req_end
    req [toplevel], 8, LEAST_W, LEAST_H
    cmp dword ptr [w_views], 0
    je 1f
    inv wl_new, "offset wl_nobody", 0
    mov [viewport], eax
    req [w_views], 1, eax, [surface]
    cmp dword ptr [w_fractional], 0
    je 1f
    inv wl_new, "offset scale_says", 0
    req [w_fractional], 1, eax, [surface]
1:  mov dword ptr [free_w], FULL_W-2*SHADOW/U
    mov dword ptr [free_h], FULL_H-2*SHADOW/U
    req [surface], 6
    mov rdi, -1
    call wl_flush
    done

# ---- what is said about it ----
leaf toplevel_says
    cmp esi, 1
    je 3f
    test esi, esi
    jnz 9f
    mov eax, [rdx]
    mov [ask_w], eax
    mov eax, [rdx+4]
    mov [ask_h], eax
    mov ecx, [rdx+8]                # bytes of the states
    shr ecx, 2
    xor eax, eax
1:  test ecx, ecx
    jz 2f
    dec ecx
    mov esi, [rdx+12+rcx*4]
    cmp esi, 31
    ja 1b
    bts eax, esi
    jmp 1b
2:  mov [ask_states], rax
9:  ret
3:  jmp do_close
.set S_MAXIMIZED, 1<<1
.set S_FULL, 1<<2
.set S_ACTIVE, 1<<4
.set S_TILED, 0xf<<5

fn xsurface_says
    test esi, esi
    jnz 9f
    mov ebx, [rdx]
    req [xsurface], 4, ebx
    # its size
    mov eax, [ask_states]
    xor ecx, ecx
    test eax, S_MAXIMIZED|S_FULL
    setnz cl
    mov [win_max], rcx
    xor ecx, ecx
    test eax, S_ACTIVE
    setnz cl
    mov [win_active], rcx
    mov r12d, SHADOW
    mov r13d, WINDOW_RADIUS
    test eax, S_MAXIMIZED|S_FULL|S_TILED
    jz 1f
    xor r12d, r12d
    xor r13d, r13d
1:  mov r14d, [ask_w]
    mov r15d, [ask_h]
    test r14d, r14d
    jz 2f
    test r15d, r15d
    jz 2f
    test r12d, r12d
    jz 3f
    mov [free_w], r14d
    mov [free_h], r15d
    jmp 3f
2:  mov r14d, [free_w]
    mov r15d, [free_h]
3:  shl r14d, 6
    shl r15d, 6
    lea r14d, [r14+r12*2]
    lea r15d, [r15+r12*2]
    cmp r14d, [win_w]
    jne 4f
    cmp r15d, [win_h]
    jne 4f
    cmp r12d, [win_margin]
    jne 4f
    cmp qword ptr [configured], 0
    jne 8f
4:  mov [win_w], r14d
    mov [win_h], r15d
    mov [win_margin], r12d
    mov [win_corner], r13d
    call window_sized
8:  mov qword ptr [configured], 1
    call damage_all
9:  done

# Works out how many pixels the window has
leaf window_sized
    mov eax, [win_w]
    call to_dots
    mov [fb_w], eax
    mov eax, [win_h]
    call to_dots
    mov [fb_h], eax
    jmp damage_all
# eax: units → eax: pixels, a half upwards, as the display server wants it
leaf to_dots
    shr eax, 6
    imul eax, [screen_scale]
    add eax, 60
    xor edx, edx
    mov ecx, 120
    div ecx
    ret

# The scale of the screen, in 120ths
leaf scale_says
    test esi, esi
    jnz 9f
    mov edi, [rdx]
    jmp scale_is
9:  ret
# edi: the scale
fn scale_is
    cmp edi, 60
    jb 9f
    cmp edi, 960
    ja 9f
    cmp edi, [screen_scale]
    je 9f
    call set_scale
    call window_sized
    call scale_keep
9:  done
# Without a fraction: the display server says it itself, or it is that of the screen the window is on
fn surface_says
    cmp dword ptr [viewport], 0
    je 1f
    cmp dword ptr [w_fractional], 0
    jne 9f
1:  cmp esi, 2
    je 2f
    test esi, esi
    jnz 9f
    cmp qword ptr [comp_version], 6
    jae 9f
    mov eax, [rdx]
    xor ecx, ecx
3:  cmp rcx, [screen_count]
    jae 9f
    lea rdx, [screens+rcx*8]
    inc ecx
    cmp [rdx], eax
    jne 3b
    add rdx, 4
2:  imul edi, dword ptr [rdx], 120
    call scale_is
9:  done

# The scale is only said once the window is on the screen. The one from last time is right nearly always, and the first picture is drawn
# with it.
fn scale_keep
    call sb_begin
    mov edi, [screen_scale]
    call sb_num
    call sb_end
    mov r12, rax
    mov r13, rdx
    inv mkdirs, [own_cache], [own_cache+8]
    lit rdx, rcx, "scale"
    inv join, [own_cache], [own_cache+8]
    inv write_file, rax, rdx, r12, r13, 0
    done
fn scale_guess
    mov ebx, 120
    lit rdx, rcx, "scale"
    inv join, [own_cache], [own_cache+8]
    inv read_file, rax, rdx
    test rax, rax
    jz 1f
    inv parse_num, rax, rdx
    jno 1f
    cmp rax, 60
    jb 1f
    cmp rax, 960
    ja 1f
    mov ebx, eax
1:  mov edi, ebx
    call set_scale
    done

# ---- what has to be drawn again ----
leaf damage_all
    xor edi, edi
    xor esi, esi
    mov edx, [fb_w]
    mov ecx, [fb_h]
# edi, esi, edx, ecx: left, top, right, bottom, in pixels
leaf damage
    mov qword ptr [dirty], 1
    xor eax, eax
    test edi, edi
    cmovs edi, eax
    test esi, esi
    cmovs esi, eax
    mov eax, offset changed
    call 1f
    .set b_, 0
    .rept BUFFERS
    mov eax, offset buffers+b_*B_BYTES+B_STALE
    call 1f
    .set b_, b_+1
    .endr
    ret
1:  cmp edi, [rax]
    jge 2f
    mov [rax], edi
2:  cmp esi, [rax+4]
    jge 3f
    mov [rax+4], esi
3:  cmp edx, [rax+8]
    jle 4f
    mov [rax+8], edx
4:  cmp ecx, [rax+12]
    jle 5f
    mov [rax+12], ecx
5:  ret
# rax: a rectangle: nothing is in it
leaf nothing_in
    mov dword ptr [rax], 0x7fffffff
    mov dword ptr [rax+4], 0x7fffffff
    mov dword ptr [rax+8], 0
    mov dword ptr [rax+12], 0
    ret

# ---- drawing ----
# → rbx: a buffer that is free and has the right size; no when there is none
fn buffer_get
    mov r12d, offset buffers
    xor r13d, r13d
1:  cmp qword ptr [r12+B_BUSY], 0
    jne 2f
    test r13, r13
    cmovz r13, r12
    # best is one that has little to be drawn again
    mov eax, [r12+B_W]
    cmp eax, [fb_w]
    jne 2f
    mov eax, [r12+B_H]
    cmp eax, [fb_h]
    jne 2f
    mov r13, r12
    jmp 3f
2:  add r12, B_BYTES
    cmp r12, offset buffers+BUFFERS*B_BYTES
    jb 1b
3:  test r13, r13
    jz 9f
    mov eax, [r13+B_W]
    cmp eax, [fb_w]
    jne 4f
    mov eax, [r13+B_H]
    cmp eax, [fb_h]
    je 8f
4:  cmp dword ptr [r13+B_ID], 0
    je 5f
    inv wl_listen, "[r13+B_ID]", "offset wl_nobody", 0
    req [r13+B_ID], 0
    mov dword ptr [r13+B_ID], 0
5:  # its memory: somewhat more than needed, so that not every step of a window that is being made larger needs new memory
    mov r14d, [fb_w]
    imul r14d, [fb_h]
    shl r14, 2
    cmp r14, [r13+B_ROOM]
    jbe 6f
    cmp qword ptr [r13+B_MAP], 0
    je 51f
    req [r13+B_POOL], 1
    inv unmap, [r13+B_MAP], [r13+B_ROOM]
    inv sys_close, [r13+B_FD]
51: mov r15, r14
    cmp qword ptr [r13+B_MAP], 0
    je 52f
    shr r15, 2
    add r15, r14
52: add r15, 4095
    and r15, -4096
    mov [r13+B_ROOM], r15
    mov edi, offset mem_name
    mov esi, 1
    sys 319                         # memfd_create
    mov [r13+B_FD], rax
    mov rdi, rax
    mov rsi, r15
    sys 77                          # ftruncate
    xor edi, edi
    mov rsi, r15
    mov edx, 3
    mov r10d, 1
    mov r8, [r13+B_FD]
    xor r9d, r9d
    sys 9                           # mmap
    test rax, rax
    js 91f
    mov [r13+B_MAP], rax
    inv wl_new, "offset wl_nobody", 0
    mov [r13+B_POOL], eax
    req [w_shm], 0, eax, r15d
    mov rdi, [r13+B_FD]
    call wl_flush
6:  inv wl_new, "offset buffer_says", r13
    mov [r13+B_ID], eax
    mov eax, [fb_w]
    mov [r13+B_W], eax
    lea edx, [rax*4]
    mov ecx, [fb_h]
    mov [r13+B_H], ecx
    push rdx
    push rcx
    req_begin [r13+B_POOL], 0
    mov edi, [r13+B_ID]
    call wl_num
    xor edi, edi
    call wl_num
    mov edi, eax
    call wl_num
    pop rdi
    call wl_num
    pop rdi
    call wl_num
    xor edi, edi                    # blue, green, red, opacity
    call wl_num
    req_end
    xor eax, eax
    mov [r13+B_STALE], eax
    mov [r13+B_STALE+4], eax
    mov eax, [fb_w]
    mov [r13+B_STALE+8], eax
    mov eax, [fb_h]
    mov [r13+B_STALE+12], eax
8:  mov rbx, r13
    mov [picked], rbx
    yes
91: inv die, "offset no_memory", 23
9:  no
.section .rodata
mem_name: .asciz "app-manager"
no_memory: .ascii "no memory for a window\n"
.section .bss
.balign 8
picked: .skip 8
# It has been read
leaf buffer_says
    mov qword ptr [rdi+B_BUSY], 0
    ret
leaf frame_says
    mov qword ptr [frame_out], 0
    ret

# Draws what has changed and hands it over, if it is time for that
fn show_frame
    cmp qword ptr [dirty], 0
    je 9f
    cmp qword ptr [configured], 0
    je 9f
    cmp qword ptr [frame_out], 0
    jne 9f
    call buffer_get
    jno 9f
    mov rbx, [picked]
    mov rax, [rbx+B_MAP]
    mov [fb], rax
    movups xmm0, [rbx+B_STALE]
    movups [clip], xmm0
    mov eax, [fb_w]
    cmp [clip+8], eax
    jle 1f
    mov [clip+8], eax
1:  mov eax, [fb_h]
    cmp [clip+12], eax
    jle 2f
    mov [clip+12], eax
2:  lea rax, [rbx+B_STALE]
    call nothing_in
    mov qword ptr [dirty], 0
    call frame_begin
    call draw_window
    call frame_end
    # handed over
    req [surface], 1, [rbx+B_ID], 0, 0
    mov eax, [changed+8]
    sub eax, [changed]
    mov ecx, [changed+12]
    sub ecx, [changed+4]
    req [surface], 9, [changed], [changed+4], eax, ecx
    mov eax, offset changed
    call nothing_in
    call say_size
    inv wl_new, "offset frame_says", 0
    req [surface], 3, eax
    req [surface], 6
    mov rdi, -1
    call wl_flush
    mov qword ptr [rbx+B_BUSY], 1
    mov qword ptr [frame_out], 1
    # something else may be under the pointer now
    call hover_again
9:  done
# How large the picture is shown, and which part of it is the window
fn say_size
    cmp dword ptr [viewport], 0
    jne 1f
    mov eax, [screen_scale]
    xor edx, edx
    mov ecx, 120
    div ecx
    cmp eax, [whole_scale]
    je 1f
    mov [whole_scale], eax
    req [surface], 8, eax
1:  mov r12d, [win_w]
    shr r12d, 6
    mov r13d, [win_h]
    shr r13d, 6
    mov r14d, [win_margin]
    shr r14d, 6
    cmp r12d, [sent_w]
    jne 2f
    cmp r13d, [sent_h]
    jne 2f
    cmp r14d, [sent_margin]
    je 9f
2:  mov [sent_w], r12d
    mov [sent_h], r13d
    mov [sent_margin], r14d
    cmp dword ptr [viewport], 0
    je 3f
    req [viewport], 2, r12d, r13d
3:  sub r12d, r14d
    sub r12d, r14d
    sub r13d, r14d
    sub r13d, r14d
    req [xsurface], 3, r14d, r14d, r12d, r13d
9:  done

# ---- the memory a frame is put together in ----
# It is given back when the next one begins: what the places say can be read until then
fn frame_begin
    cmp qword ptr [frame_heap], 0
    jne 1f
    mov edi, FRAME_ROOM
    call map_private
    mov [frame_heap], rax
    mov [frame_at], rax
1:  mov rax, [heap_at]
    mov [kept_at], rax
    mov rax, [heap_end]
    mov [kept_end], rax
    mov rax, [frame_at]
    mov [heap_at], rax
    mov rcx, [frame_heap]
    add rcx, FRAME_ROOM
    mov [heap_end], rcx
    inv heap_release, [frame_heap]
    done
leaf frame_end
    mov rax, [heap_at]
    mov [frame_at], rax
    mov rax, [kept_at]
    mov [heap_at], rax
    mov rax, [kept_end]
    mov [heap_end], rax
    ret

# ---- its buttons ----
leaf do_minimize
    sub rsp, 8
    req [toplevel], 13
    add rsp, 8
    ret
leaf do_maximize
    sub rsp, 8
    cmp qword ptr [win_max], 0
    jne 1f
    req [toplevel], 9
    jmp 2f
1:  req [toplevel], 10
2:  add rsp, 8
    ret
# The user moves the window or makes it larger; the display server does the rest.
# edi: serial
leaf window_move
    mov eax, edi
    req [toplevel], 5, [w_seat], eax
    ret
# edi: serial, esi: edges: 1 top, 2 bottom, 4 left, 8 right
leaf window_resize
    mov eax, edi
    req [toplevel], 6, [w_seat], eax, esi
    ret
# edi: serial, esi, edx: where
leaf window_menu
    mov eax, edi
    req [toplevel], 4, [w_seat], eax, esi, edx
    ret
# → yes if there is a buffer to draw into
leaf buffer_free
    mov eax, offset buffers
1:  cmp qword ptr [rax+B_BUSY], 0
    je 2f
    add rax, B_BYTES
    cmp rax, offset buffers+BUFFERS*B_BYTES
    jb 1b
    xor eax, eax
    ret
2:  test eax, eax
    ret
