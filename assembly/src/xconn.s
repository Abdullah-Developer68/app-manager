# The other connection to Xwayland: as a program of X, namely the one that manages its windows. Requests are written one after another;
# when one is answered, that is waited for with x_reply, and events that come meanwhile are kept.
.include "macros.inc"
.include "layer.inc"

.set XOUT_ROOM, 262144+65536
.set XIN_ROOM, 524288
.set EVENTS, 8192
.set FDS, 64

.section .bss
.balign 16
.globl x_fd, x_seq, x_root, x_visual, x_room, x_got, atoms
x_fd: .skip 8
x_out: .skip XOUT_ROOM
x_out_len: .skip 8
x_from: .skip 8                     # where the request that is being written begins
x_seq: .skip 8                      # how many were written
x_in: .skip XIN_ROOM+64
x_in_at: .skip 8                    # what has been dealt with
x_in_len: .skip 8
x_got: .skip XIN_ROOM               # the last answer
x_fds: .skip 4*FDS+8                # (none ever come)
.balign 16
events: .skip EVENTS*32
.globl ev_first, ev_last, events
ev_first: .skip 8
ev_last: .skip 8
x_root: .skip 8
x_visual: .skip 8
x_room: .skip 8                     # how many bytes a request may have
id_base: .skip 8
id_last: .skip 8
atoms: .skip ATOMS*4

# ---- requests ----
# edi: its number, and a byte above it. Keeps all other registers, as do the next two.
leaf x_begin
    push rax
    cmp qword ptr [x_out_len], XOUT_ROOM-131072
    jb 1f
    push rcx
    push rdx
    push rsi
    push r8
    push r9
    push r10
    push r11
    push rdi
    call x_flush
    pop rdi
    pop r11
    pop r10
    pop r9
    pop r8
    pop rsi
    pop rdx
    pop rcx
1:  mov rax, [x_out_len]
    mov [x_from], rax
    mov [x_out+rax], edi
    add rax, 4
    mov [x_out_len], rax
    pop rax
    ret
leaf x_num
    push rax
    mov rax, [x_out_len]
    mov [x_out+rax], edi
    add rax, 4
    mov [x_out_len], rax
    pop rax
    ret
# → eax: its place in the queue
leaf x_end
    mov rax, [x_out_len]
    mov rdi, [x_from]
    sub rax, rdi
    shr eax, 2
    mov [x_out+rdi+2], ax
    inc qword ptr [x_seq]
    mov eax, [x_seq]
    ret
# rdi, rsi: bytes, filled up to whole numbers
leaf x_bytes
    mov rcx, rsi
    mov rsi, rdi
    mov rdi, [x_out_len]
    add rdi, offset x_out
    mov rdx, rcx
    rep movsb
    neg edx
    and edx, 3
    mov ecx, edx
    xor eax, eax
    rep stosb
    sub rdi, offset x_out
    mov [x_out_len], rdi
    ret
fn x_flush
    mov rdx, [x_out_len]
    test rdx, rdx
    jz 9f
    inv send_all, [x_fd], "offset x_out", , -1
    jyes 1f
    mov qword ptr [quit], 1
1:  mov qword ptr [x_out_len], 0
9:  done

# ---- answers and events ----
# Takes in what has come. → yes as long as Xwayland is there
fn x_receive
    # what has been dealt with makes room
    mov rcx, [x_in_len]
    mov rax, [x_in_at]
    test rax, rax
    jz 1f
    sub rcx, rax
    mov [x_in_len], rcx
    lea rsi, [x_in+rax]
    mov edi, offset x_in
    rep movsb
    mov qword ptr [x_in_at], 0
1:  mov rax, [x_in_len]
    mov edx, XIN_ROOM
    sub rdx, rax
    jz 9f
    lea rsi, [x_in+rax]
    inv receive, [x_fd], , , "offset x_fds"
    test rax, rax
    js 8f
    add [x_in_len], rax
9:  yes
8:  mov qword ptr [quit], 1
    no
# Goes through what has come: events are kept. edi: an answer that is waited for, 0: none → rax: that answer, -1: there is none because
# something went wrong, 0: it has not come yet
fn x_parse
    mov r12d, edi
1:  mov rbx, [x_in_at]
    mov r13, [x_in_len]
    sub r13, rbx
    cmp r13, 32
    jb 7f
    add rbx, offset x_in
    movzx eax, byte ptr [rbx]
    and eax, 0x7f
    cmp eax, 1
    jbe 11f
    cmp eax, 35                     # (an event that can be longer)
    jne 5f
11: mov r14d, 32
    test eax, eax
    jz 3f
    mov ecx, [rbx+4]
    lea r14, [rcx*4+32]
    cmp r14, XIN_ROOM
    ja 8f
    cmp r14, r13
    ja 7f
    cmp eax, 1
    jne 4f
    call 9f
    jne 4f
    # the answer
    add [x_in_at], r14
    mov rsi, rbx
    mov edi, offset x_got
    mov ecx, r14d
    rep movsb
    mov dword ptr [rdi], 0
    mov eax, offset x_got
    done
3:  call 9f
    jne 4f
    add [x_in_at], r14
    mov rax, -1
    done
4:  add [x_in_at], r14
    jmp 1b
5:  add qword ptr [x_in_at], 32
    mov rax, [ev_last]
    mov rcx, rax
    sub rcx, [ev_first]
    cmp rcx, EVENTS
    jae 1b
    and eax, EVENTS-1
    shl eax, 5
    movups xmm0, [rbx]
    movups xmm1, [rbx+16]
    movaps [events+rax], xmm0
    movaps [events+rax+16], xmm1
    inc qword ptr [ev_last]
    jmp 1b
8:  mov qword ptr [quit], 1
7:  xor eax, eax
    done
9:  # is it about the request that is waited for?
    test r12d, r12d
    jz 91f
    cmp [rbx+2], r12w
    ret
91: cmp rbx, r12
    ret

# → nz if events wait to be dealt with
fn x_queued
    xor edi, edi
    call x_parse
    mov rax, [ev_last]
    sub rax, [ev_first]
    done

# edi: the place of a request in the queue → rax: its answer (in x_got), or 0. Meanwhile everybody else is served.
fn x_reply
    mov r12d, edi
1:  mov edi, r12d
    call x_parse
    test rax, rax
    js 8f
    jnz 9f
    cmp qword ptr [quit], 0
    jne 8f
    call flush_all
    mov edi, 2
    call layer_wait
    jmp 1b
8:  xor eax, eax
9:  test rax, rax
    done
fn flush_all
    call x_flush
    mov rdi, -1
    call w_flush
    mov rdi, -1
    call wl_flush
    done

# Waits until somebody has something to say, and hears them. edi: 1: Xwayland is not ready yet, 2: something has to be done first: only
# the connections
.set MOST_FDS, 16
fn layer_wait, MOST_FDS
    mov r12d, edi
    lea rbx, [rbp-48-(MOST_FDS-1)*8]
    mov eax, [wl_fd]
    mov [rbx], eax
    mov eax, [w_fd]
    mov [rbx+8], eax
    mov eax, [x_fd]
    cmp r12d, 1
    jne 1f
    mov eax, [ready_fd]
1:  mov [rbx+16], eax
    mov dword ptr [rbx+4], 1
    mov dword ptr [rbx+12], 1
    mov dword ptr [rbx+20], 1
    lea r13, [rbx+24]
    mov r15, -1
    test r12d, r12d
    jnz 2f
    mov rdi, r13
    call clips_poll                 # rdi: pollfds → rax: behind them, rdx: how long
    mov r13, rax
    mov r15, rdx
2:  mov r14, r13
    sub r14, rbx
    shr r14d, 3
    inv poll, rbx, r14, r15
    test rax, rax
    js 9f
    cmp word ptr [rbx+14], 0
    je 3f
    call w_read
    jno 9f
3:  cmp word ptr [rbx+6], 0
    je 4f
    call wl_read
    jno 9f
4:  cmp word ptr [rbx+22], 0
    je 6f
    cmp r12d, 1
    jne 5f
    call ready_read
    jmp 6f
5:  call x_receive
6:  test r12d, r12d
    jnz 9f
    lea rdi, [rbx+24]
    mov rsi, r13
    call clips_ready
9:  done

# ---- beginning ----
# → yes when X answers
fn x_open
    mov dword ptr [x_out], 'l'
    mov word ptr [x_out+2], 11
    mov qword ptr [x_out+4], 0
    mov qword ptr [x_out_len], 12
1:  call flush_all
    cmp qword ptr [quit], 0
    jne 9f
    mov edi, 2
    call layer_wait
    mov rax, [x_in_len]
    cmp rax, 8
    jb 1b
    movzx ecx, word ptr [x_in+6]
    lea rcx, [rcx*4+8]
    cmp rax, rcx
    jb 1b
    mov [x_in_at], rcx
    cmp byte ptr [x_in], 1
    jne 9f
    mov eax, [x_in+12]
    mov [id_base], eax
    movzx eax, word ptr [x_in+26]
    shl eax, 2
    mov [x_room], rax
    movzx eax, word ptr [x_in+24]   # the name of whoever made it
    add eax, 3
    and eax, -4
    movzx ecx, byte ptr [x_in+29]
    lea eax, [rax+rcx*8+40]
    mov ecx, [x_in+rax]
    mov [x_root], ecx
    mov ecx, [x_in+rax+32]
    mov [x_visual], ecx
    # the names of everything
    mov ebx, offset atom_names
    mov r12d, [x_seq]
2:  cmp qword ptr [rbx], 0
    je 3f
    inv x_ask_atom, [rbx], [rbx+8]
    add rbx, 16
    jmp 2b
3:  xor ebx, ebx
4:  inc r12d
    mov edi, r12d
    call x_reply
    jz 9f
    mov eax, [rax+8]
    mov [atoms+rbx*4], eax
    inc ebx
    cmp ebx, ATOMS
    jb 4b
    yes
9:  no
.section .rodata
.macro atom_name name
    .pushsection .rodata.text, "a", @progbits
771: .ascii "\name"
772: .byte 0
    .popsection
    .quad 771b, 772b-771b
.endm
.balign 8
atom_names:
    each_atom atom_name
    .quad 0

# → eax: a number for something new
leaf x_id
    inc qword ptr [id_last]
    mov eax, [id_last]
    add eax, [id_base]
    ret
# rdi, rsi: a name → eax: the place of the question what number it has
fn x_ask_atom
    mov rbx, rdi
    mov r12, rsi
    xr_begin 16
    mov edi, r12d
    call x_num
    inv x_bytes, rbx, r12
    xr_end
    done
# rdi, rsi: a name → eax: its number
fn x_atom
    call x_ask_atom
    mov edi, eax
    call x_reply
    jz 9f
    mov eax, [rax+8]
9:  done
# rdi, rsi: an extension → eax: its number, or 0, edx: that of its first event
fn x_extension
    mov rbx, rdi
    mov r12, rsi
    xr_begin 98
    mov edi, r12d
    call x_num
    inv x_bytes, rbx, r12
    xr_end
    mov edi, eax
    call x_reply
    jz 9f
    movzx edx, byte ptr [rax+10]
    cmp byte ptr [rax+8], 0
    movzx eax, byte ptr [rax+9]
    jne 9f
    xor eax, eax
9:  done

# ---- properties ----
# edi: window, esi: which, edx: of what type, ecx: at most this many numbers → eax: the place of the question. The answer has the type at 8,
# how much more there is at 12, how many items at 16, and they begin at 32.
leaf x_ask_prop
    mov eax, edi
    xr_begin 20
    mov edi, eax
    call x_num
    mov edi, esi
    call x_num
    mov edi, edx
    call x_num
    xor edi, edi
    call x_num
    mov edi, ecx
    call x_num
    jmp x_end
# edi: window, esi: which, edx: of what type, ecx: 8 or 32 bits, r8: what, r9: how many of these
fn x_set_prop
    mov ebx, ecx
    mov r12, r8
    mov r13d, r9d
    mov eax, edi
    xr_begin 18
    mov edi, eax
    call x_num
    mov edi, esi
    call x_num
    mov edi, edx
    call x_num
    mov edi, ebx
    call x_num
    mov edi, r13d
    call x_num
    mov rsi, r13
    cmp ebx, 32
    jne 1f
    shl rsi, 2
1:  mov rdi, r12
    call x_bytes
    xr_end
    done
