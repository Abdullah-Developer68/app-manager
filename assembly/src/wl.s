# The display server: the connection to it, messages, and the objects both sides know. The protocol is Wayland, spoken directly.
.include "macros.inc"
.include "wl.inc"

.set OUT_ROOM, 65536
.set IN_ROOM, 65536
.set OBJECTS, 20480                 # (the display layer passes on Xwayland's own, whose numbers are the lower ones)
.set THEIRS, 1024
.set FDS, 64
.set SCREENS, 16

.section .bss
.balign 16
.globl wl_what, wl_fd, wl_registry, out, out_len, in_data, objects, next_id, first_own, others_gone
wl_fd: .skip 8
out: .skip OUT_ROOM+64
out_len: .skip 8
out_start: .skip 8                  # of the message that is being written
wl_what: .skip 8
in_data: .skip IN_ROOM+64
in_len: .skip 8
in_fds: .skip 4*FDS                 # descriptors that came and nobody has taken yet
in_fds_len: .skip 8
objects: .skip OBJECTS*16           # ours: who listens to each, and with what
theirs: .skip THEIRS*16             # those the display server made
next_id: .skip 8
first_own: .skip 8                  # objects with a lower number belong to somebody we speak for…
others_gone: .skip 8                # …and this is told when one of those is gone (rdx: what was said)
free_ids: .skip OBJECTS*4
free_count: .skip 8
wl_registry: .skip 8
addr: .skip 128
control: .skip 256
name_buf: .skip 64

# ---- the connection ----
.section .rodata
w_socket: .asciz "WAYLAND_SOCKET"
w_display: .asciz "WAYLAND_DISPLAY"
w_runtime: .asciz "XDG_RUNTIME_DIR"

# → yes when there is one
fn wl_connect, 2
    mov qword ptr [next_id], 2
    # somebody may have connected for us
    mov edi, offset w_socket
    call getenv
    test rax, rax
    jz 1f
    inv parse_num, rax, rdx
    jno 1f
    mov [wl_fd], rax
    yes
1:  mov edi, offset w_display
    call getenv
    test rdx, rdx
    jnz 2f
    lit rax, rdx, "wayland-0"
2:  mov r12, rax
    mov r13, rdx
    cmp byte ptr [r12], '/'
    je 3f
    mov edi, offset w_runtime
    call getenv
    test rdx, rdx
    jz 9f
    inv join, rax, rdx, r12, r13
    mov r12, rax
    mov r13, rdx
3:  cmp r13, 107
    ja 9f
    mov word ptr [addr], 1
    mov edi, offset addr+2
    mov rsi, r12
    mov rcx, r13
    rep movsb
    mov byte ptr [rdi], 0
    mov edi, 1
    mov esi, 0x80001                # a stream, closed in programs that are started
    xor edx, edx
    sys 41                          # socket
    test rax, rax
    js 9f
    mov [wl_fd], rax
    mov rdi, rax
    mov esi, offset addr
    lea edx, [r13+3]
    sys 42                          # connect
    test rax, rax
    js 9f
    yes
9:  no

# ---- objects ----
# rdi: who listens, rsi: what it gets → eax: a new object. Changes only rcx and rdx.
leaf wl_new
    mov rcx, [free_count]
    test rcx, rcx
    jz 1f
    dec rcx
    mov [free_count], rcx
    mov eax, [free_ids+rcx*4]
    jmp 2f
1:  mov eax, [next_id]
    inc qword ptr [next_id]
    cmp eax, OBJECTS
    jae 9f
2:  mov ecx, eax
    shl ecx, 4
    mov [objects+rcx], rdi
    mov [objects+rcx+8], rsi
    ret
9:  lit rdi, rsi, "too many objects\n"
    jmp die
# edi: one of them, rsi: who listens to it from now on, rdx: with what
leaf wl_listen
    cmp edi, 0xff000000
    jae 1f
    shl edi, 4
    mov [objects+rdi], rsi
    mov [objects+rdi+8], rdx
    ret
1:  sub edi, 0xff000000
    cmp edi, THEIRS
    jae 2f
    shl edi, 4
    mov [theirs+rdi], rsi
    mov [theirs+rdi+8], rdx
2:  ret
# For those that have nothing to say, or that are on their way out
.globl wl_nobody
leaf wl_nobody
    ret

# ---- messages to it ----
# edi: object, [wl_what]: which. Keeps all registers but edi, as do the next two.
leaf wl_begin
    push rax
    cmp qword ptr [out_len], OUT_ROOM-8192
    jb 1f
    push rcx
    push rdx
    push rsi
    push r8
    push r9
    push r10
    push r11
    push rdi
    mov rdi, -1
    call wl_flush
    pop rdi
    pop r11
    pop r10
    pop r9
    pop r8
    pop rsi
    pop rdx
    pop rcx
1:  mov rax, [out_len]
    mov [out_start], rax
    mov [out+rax], edi
    mov edi, [wl_what]
    mov [out+rax+4], edi
    add rax, 8
    mov [out_len], rax
    pop rax
    ret
# edi: a number
leaf wl_num
    push rax
    mov rax, [out_len]
    mov [out+rax], edi
    add rax, 4
    mov [out_len], rax
    pop rax
    ret
leaf wl_end
    push rax
    mov rax, [out_len]
    mov rdi, [out_start]
    sub rax, rdi
    shl eax, 16
    or [out+rdi+4], eax
    pop rax
    ret
# rdi, rsi: text (at most 4000 bytes)
leaf wl_text
    mov rdx, rsi
    mov rsi, rdi
    lea edi, [rdx+1]
    call wl_num
    mov rax, [out_len]
    lea rdi, [out+rax]
    lea ecx, [rdx+4]
    and ecx, -4                     # with a zero, and filled up to whole numbers
    add rax, rcx
    mov [out_len], rax
    mov dword ptr [rdi+rcx-4], 0
    mov ecx, edx
    rep movsb
    ret

# rdi: a whole message by somebody else: it goes out as it is
leaf wl_pass
    push rdi
    movzx ecx, word ptr [rdi+6]
    add rcx, [out_len]
    cmp rcx, OUT_ROOM
    jbe 1f
    push rdi
    mov rdi, -1
    call wl_flush
    pop rdi
1:  pop rsi
    movzx ecx, word ptr [rsi+6]
    mov rdi, [out_len]
    add [out_len], rcx
    add rdi, offset out
    rep movsb
    ret

# Sends what has been written. rdi: a descriptor that goes with it, or -1
fn wl_flush
    mov rcx, rdi
    inv send_all, [wl_fd], "offset out", [out_len]
    jyes 1f
    mov qword ptr [quit], 1         # nobody is listening any more
1:  mov qword ptr [out_len], 0
    done
# rdi: a connection, rsi, rdx: what to send there, rcx: a descriptor that goes with it, or -1 → yes if it was sent
fn send_all, 10
    mov rbx, rdi
    mov r13, rsi
    lea r14, [rsi+rdx]
    mov r12, rcx
1:  mov rax, r14
    sub rax, r13
    jz 9f
    mov [rbp+v1], r13               # iovec
    mov [rbp+v0], rax
    xor eax, eax
    lea rdi, [rbp+v8]
    mov ecx, 7
    rep stosq
    # v8…v2: a msghdr
    lea rax, [rbp+v1]
    mov [rbp+v8+16], rax
    mov qword ptr [rbp+v8+24], 1
    cmp r12d, -1
    je 2f
    mov qword ptr [control], 20
    mov dword ptr [control+8], 1    # SOL_SOCKET
    mov dword ptr [control+12], 1   # SCM_RIGHTS
    mov [control+16], r12d
    mov dword ptr [control+20], 0
    mov qword ptr [rbp+v8+32], offset control
    mov qword ptr [rbp+v8+40], 24
2:  mov rdi, rbx
    lea rsi, [rbp+v8]
    mov edx, 0x4000                 # MSG_NOSIGNAL
    sys 46                          # sendmsg
    cmp rax, -4
    je 1b
    test rax, rax
    js 8f
    add r13, rax
    mov r12, -1
    jmp 1b
9:  yes
8:  no
# iovec is [rbp+v1], [rbp+v0]: a place and a length, the lower one first

# ---- messages from it ----
# Reads what is there, without waiting. rdi: a connection, rsi, rdx: where to and how much, rcx: where descriptors go (FDS of them, and
# how many there are after that) → rax: bytes, 0 when there is nothing now, -1 when the other side has gone
fn receive, 10
    mov rbx, rdi
    mov r14, rcx
    mov [rbp+v1], rsi
    mov [rbp+v0], rdx
1:  xor eax, eax
    lea rdi, [rbp+v8]
    mov ecx, 7
    rep stosq
    lea rax, [rbp+v1]
    mov [rbp+v8+16], rax
    mov qword ptr [rbp+v8+24], 1
    mov qword ptr [rbp+v8+32], offset control
    mov qword ptr [rbp+v8+40], 256
    mov rdi, rbx
    lea rsi, [rbp+v8]
    mov edx, 0x40000040             # do not wait; descriptors are closed in programs that are started
    sys 47                          # recvmsg
    cmp rax, -4
    je 1b
    cmp rax, -11
    je 7f
    test rax, rax
    jle 8f
    mov r15, rax
    # descriptors
    mov rbx, [rbp+v8+40]            # how long the additions are
    mov r12d, offset control
    add rbx, r12
2:  lea rax, [r12+16]
    cmp rax, rbx
    ja 4f
    mov r13, [r12]
    cmp r13, 16
    jb 4f
    mov rax, 0x100000001            # descriptors
    cmp [r12+8], rax
    jne 3f
    lea rsi, [r13-16]
    shr esi, 2
    lea rdx, [r12+16]
21: test esi, esi
    jz 3f
    mov eax, [rdx]
    mov rcx, [r14+4*FDS]
    cmp ecx, FDS
    jae 3f
    mov [r14+rcx*4], eax
    inc qword ptr [r14+4*FDS]
    add rdx, 4
    dec esi
    jmp 21b
3:  add r13, 7
    and r13, -8
    add r12, r13
    jmp 2b
4:  mov rax, r15
    done
7:  xor eax, eax
    done
8:  mov rax, -1
    done
# rdi: descriptors that came, as above → eax: the first of them, or -1
leaf take_fd
    mov eax, -1
    mov rcx, [rdi+4*FDS]
    test rcx, rcx
    jz 9f
    mov eax, [rdi]
    dec rcx
    mov [rdi+4*FDS], rcx
    lea rsi, [rdi+4]
    rep movsd
9:  ret

# Reads what has come and passes it on. → yes as long as the connection holds
fn wl_read
    mov rax, [in_len]
    mov edx, IN_ROOM
    sub rdx, rax
    lea rsi, [in_data+rax]
    inv receive, [wl_fd], , , "offset in_fds"
    test rax, rax
    jz 9f
    js 8f
    add [in_len], rax
    # the messages that are complete
    xor r12d, r12d
5:  mov rax, [in_len]
    sub rax, r12
    cmp rax, 8
    jb 6f
    lea rbx, [in_data+r12]
    mov r13d, [rbx+4]
    shr r13d, 16                    # how long it is
    cmp r13d, 8
    jb 8f
    cmp r13, rax
    ja 6f
    add r12, r13
    mov ecx, [rbx]
    cmp ecx, 1
    jne 51f
    call display_says
    jmp 5b
51: mov eax, ecx
    cmp ecx, 0xff000000
    jae 52f
    cmp ecx, OBJECTS
    jae 5b
    shl eax, 4
    add eax, offset objects
    jmp 53f
52: sub eax, 0xff000000
    cmp eax, THEIRS
    jae 5b
    shl eax, 4
    add eax, offset theirs
53: mov r8, [rax]
    test r8, r8
    jz 5b
    mov rdi, [rax+8]
    movzx esi, word ptr [rbx+4]
    lea rdx, [rbx+8]
    call r8
    jmp 5b
6:  # what is left goes to the front
    mov rcx, [in_len]
    sub rcx, r12
    mov [in_len], rcx
    lea rsi, [in_data+r12]
    mov edi, offset in_data
    rep movsb
9:  yes
8:  mov qword ptr [quit], 1
    no
# The display itself: rbx: the message
fn display_says
    cmp word ptr [rbx+4], 0
    jne 2f
    # we did something wrong: it will not talk to us any more
    call sb_begin
    say_ "app-manager-asm: the display server says: "
    mov esi, [rbx+16]
    dec esi
    lea rdi, [rbx+20]
    call sb_str
    say_ " (object "
    mov edi, [rbx+8]
    call sb_num
    say_ ")\n"
    call sb_end
    inv die, rax, rdx
2:  # an object of ours is gone: its number can be used again
    mov eax, [rbx+8]
    cmp eax, OBJECTS
    jae 9f
    cmp eax, [first_own]
    jb 3f
    mov ecx, eax
    shl ecx, 4
    mov qword ptr [objects+rcx], 0
    mov rcx, [free_count]
    cmp ecx, OBJECTS
    jae 9f
    mov [free_ids+rcx*4], eax
    inc qword ptr [free_count]
9:  done
3:  lea rdx, [rbx+8]
    call qword ptr [others_gone]
    done
# → eax: the descriptor that came with the message that is being read, or -1
leaf wl_take_fd
    mov edi, offset in_fds
    jmp take_fd

# Sends what has been written and waits for an answer to everything: what the display server says until then is passed on
fn wl_roundtrip, 1
    mov qword ptr [synced], 0
    inv wl_new, "offset sync_done", 0
    req 1, 0, eax
    mov rdi, -1
    call wl_flush
1:  cmp qword ptr [synced], 0
    jne 9f
    cmp qword ptr [quit], 0
    jne 9f
    call wl_wait
    jmp 1b
9:  done
.section .bss
.balign 8
synced: .skip 8
leaf sync_done
    mov qword ptr [synced], 1
    ret
# Waits until something comes, and passes it on
fn wl_wait, 1
    mov eax, [wl_fd]
    mov [rbp+v0], eax
    mov dword ptr [rbp+v0+4], 1
    lea rdi, [rbp+v0]
    mov esi, 1
    mov rdx, -1
    call poll
    call wl_read
    done

# ---- what it can do ----
.section .bss
.balign 8
.globl comp_version, w_compositor, w_shm, w_base, w_seat, w_data, w_views, w_fractional, w_shapes, w_activation, seat_version
w_compositor: .skip 8
w_shm: .skip 8
w_base: .skip 8
w_seat: .skip 8
w_data: .skip 8
w_views: .skip 8
w_fractional: .skip 8
w_shapes: .skip 8
w_activation: .skip 8
seat_version: .skip 8
comp_version: .skip 8
.globl wl_wants, wl_screens
wl_wants: .skip 8                   # what of all that is asked for: a table of `wanted`
wl_screens: .skip 8                 # and the screens too
leaf wl_registry_get
    sub rsp, 8
    inv wl_new, "offset registry_says", 0
    mov [wl_registry], eax
    req 1, 1, eax
    add rsp, 8
    ret
fn registry_says
    test esi, esi
    jnz 9f
    mov rbx, rdx
    mov r14d, [rbx+4]
    dec r14d                        # the name of the interface
    lea r15d, [r14+4]
    and r15d, -4
    mov r15d, [rbx+r15+8]           # its version
    mov r12, [wl_wants]
1:  cmp qword ptr [r12], 0
    je 7f
    lea rdi, [rbx+8]
    inv str_eq, , r14, [r12], [r12+8]
    jyes 2f
    add r12, 48
    jmp 1b
2:  mov r13, [r12+24]
    cmp dword ptr [r13], 0
    jne 9f                          # (a second seat, say)
    cmp r15, [r12+16]
    cmova r15, [r12+16]
    mov rax, [r12+40]
    test rax, rax
    jz 3f
    mov [rax], r15
3:  inv wl_new, [r12+32], 0
    mov [r13], eax
    call 8f
    done
7:  # the screens: only of use when there is nothing better to tell the scale from
    cmp qword ptr [wl_screens], 0
    je 9f
    lea rdi, [rbx+8]
    if_is rdi, r14, "wl_output", 71f
    done
71: mov eax, 2
    cmp r15d, eax
    cmova r15d, eax
    mov rax, [screen_count]
    cmp eax, SCREENS
    jae 9f
    inc qword ptr [screen_count]
    lea r13, [screens+rax*8]
    mov dword ptr [r13+4], 1
    inv wl_new, "offset screen_says", r13
    mov [r13], eax
    call 8f
9:  done
8:  # rbx: what was announced, r14: length of its name, r15: version, r13: where the object is
    push rax
    req_begin [wl_registry], 0
    mov edi, [rbx]
    call wl_num
    lea rdi, [rbx+8]
    mov rsi, r14
    call wl_text
    mov edi, r15d
    call wl_num
    mov edi, [r13]
    call wl_num
    req_end
    pop rax
    ret
.section .bss
.balign 8
.globl screens, screen_count
screens: .skip SCREENS*8            # each: the object, and its scale
screen_count: .skip 8
leaf screen_says
    cmp esi, 3
    jne 1f
    mov eax, [rdx]
    mov [rdi+4], eax
1:  ret
# "are you still there?"
fn base_says
    test esi, esi
    jnz 9f
    mov ebx, [rdx]
    req [w_base], 3, ebx
    mov rdi, -1
    call wl_flush
9:  done
