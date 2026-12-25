# The display layer: a private Xwayland whose windows show up on the desktop as ordinary ones, with every pixel of theirs being one of the
# screen's. GNOME's own Xwayland gives programs a screen in larger units and enlarges what they draw, which blurs it.
#
# To Xwayland, this is the desktop; to the desktop, it is a program. What either says is a message about an object, and most of them are
# passed on as they are, because objects have the same numbers on both sides: Xwayland's are the ones below OWN_IDS, ours the others.
# The tables below say what is not simply passed on. surface.s has what becomes of windows, seat.s what the user does, xwm.s the part
# of a window manager, which Xwayland needs too.
.include "macros.inc"
.include "layer.inc"

.set W_ROOM, 65536
.set FDS, 64

.section .bss
.balign 16
w_out: .skip W_ROOM+64              # on its way to Xwayland
w_out_len: .skip 8
w_in: .skip W_ROOM+64
w_in_len: .skip 8
w_fds: .skip 4*FDS
.skip 8                             # (how many)
.globl id_kinds, w_fd, ready_fd, least_x, least_y, w_display, w_display_len, x_seat, outs, cur_scale, l_scale
id_kinds: .skip OWN_IDS                # what each of Xwayland's objects is
.balign 8
w_fd: .skip 8                       # the connection to Xwayland
ready_fd: .skip 8                   # where Xwayland says that it is ready
xw_pid: .skip 8
x_seat: .skip 8                     # its seat
outs: .skip OUTS*O_BYTES
cur_scale: .skip 8                  # of the screen, in 120ths
l_scale: .skip 8                    # what programs shall draw at, in 1000ths
w_display: .skip 32                 # the name programs find it by, such as `:3`, and the end of the line
w_display_got: .skip 8
w_display_len: .skip 8
least_x: .skip 4                    # the screens' upper left corner
least_y: .skip 4
passed: .skip 8
last_gone: .skip 8

# ---- what Xwayland asks for ----
.section .rodata
# asks WHO, KIND, HOW: who sees to it (0: it is passed on), what kind of object is made by it (its number is the first argument), and
# whether the object that is asked is gone afterwards
.macro asks who=0, kind=0, how=0
    .quad \who
    .long \kind, \how
.endm
.set DIES, 1
.balign 8
t_display:
    asks 0, K_CALLBACK              # sync
    asks 0, K_REGISTRY              # get_registry
t_registry:
    asks ask_bind
t_compositor:
    asks ask_surface, K_SURFACE
    asks 0, K_REGION
t_surface:
    asks ask_destroy, 0, DIES
    asks ask_attach
    asks ask_later                  # damage
    asks ask_frame, K_CALLBACK
    asks ask_nothing                # set_opaque_region
    asks 0                          # set_input_region
    asks ask_later                  # commit
    asks 0                          # set_buffer_transform
    asks 0                          # set_buffer_scale
    asks ask_later                  # damage_buffer
    asks ask_later                  # offset
t_region:
    asks 0, 0, DIES
    asks ask_region
    asks ask_region
t_shm:
    asks pass_fd, K_POOL
    asks 0, 0, DIES
t_pool:
    asks ask_shm_buffer, K_BUFFER
    asks 0, 0, DIES
    asks 0                          # resize
t_buffer:
    asks ask_buffer_gone, 0, DIES
t_seat:
    asks 0, K_POINTER
    asks 0, K_KEYBOARD
    asks 0, K_TOUCH
    asks 0, 0, DIES
t_output:
    asks ask_out_gone, 0, DIES
t_pointer:
    asks ask_cursor
    asks 0, 0, DIES
t_constraints:
    asks 0, 0, DIES
    asks 0, K_LOCKED
    asks 0, K_CONFINED
t_locked:
    asks 0, 0, DIES
    asks ask_hint
    asks 0
t_relatives:
    asks 0, 0, DIES
    asks 0, K_RELATIVE
t_dmabuf:
    asks 0, 0, DIES
    asks 0, K_PARAMS
    asks 0, K_FEEDBACK
    asks 0, K_FEEDBACK
t_params:
    asks 0, 0, DIES
    asks pass_fd                    # add
    asks 0                          # create
    asks ask_dma_buffer, K_BUFFER   # create_immed
t_drm:
    asks 0                          # authenticate
    asks ask_drm_buffer, K_BUFFER
    asks ask_drm_buffer, K_BUFFER
    asks ask_prime_buffer, K_BUFFER
t_syncs:
    asks 0, 0, DIES
    asks 0, K_SYNC
    asks pass_fd, K_TIMELINE
t_dies:                             # for all that can only be destroyed, or whose other requests need nothing
    asks 0, 0, DIES
t_shell:
    asks ask_unshell, 0, DIES
    asks ask_link, K_LINK
t_link:
    asks ask_serial
    asks ask_unshell, 0, DIES

# of each kind: who hears what the desktop says about it, its table, and how long that is
.macro kind says, table=t_dies, count=1
    .quad \says, \table, \count
.endm
.balign 8
kind_tab:
    kind 0, 0, 0
    kind to_x, t_display, 2
    kind registry_tells, t_registry, 1
    kind to_x, t_compositor, 2
    kind surface_tells, t_surface, 11
    kind to_x, t_region, 3
    kind to_x, t_shm, 2
    kind to_x, t_pool, 3
    kind to_x, t_buffer, 1
    kind to_x, t_seat, 4
    kind pointer_tells, t_pointer, 2
    kind keyboard_tells
    kind touch_tells
    kind output_tells, t_output
    kind to_x, t_relatives, 2
    kind to_x
    kind to_x, t_constraints, 3
    kind to_x, t_locked, 3
    kind to_x
    kind to_x, t_dmabuf, 4
    kind to_x, t_params, 4
    kind feedback_tells
    kind to_x, t_drm, 4
    kind to_x, t_syncs, 3
    kind to_x
    kind to_x
    kind to_x, t_dies, 0
    kind to_x, t_shell, 2
    kind to_x, t_link, 2

# What the desktop offers that Xwayland is to know about. Not that it can enlarge things, for one, nor how large screens are in its units.
.macro offers name, kind
    .pushsection .rodata.text, "a", @progbits
771: .ascii "\name"
772: .byte 0
    .popsection
    .quad 771b, 772b-771b, \kind
.endm
.balign 8
offered:
    offers "wl_compositor", K_COMPOSITOR
    offers "wl_shm", K_SHM
    offers "wl_seat", K_SEAT
    offers "wl_output", K_OUTPUT
    offers "zwp_relative_pointer_manager_v1", K_RELATIVES
    offers "zwp_linux_dmabuf_v1", K_DMABUF
    offers "zwp_pointer_constraints_v1", K_CONSTRAINTS
    offers "wl_drm", K_DRM
    offers "wp_linux_drm_syncobj_manager_v1", K_SYNCS
offered_here:
    offers "xwayland_shell_v1", K_SHELL
    .quad 0
.balign 4
shell_offer:                        # that this last one is there
    .long 0, 0
    .long 0x7ffffff0, 18
    .asciz "xwayland_shell_v1"
    .balign 4
    .long 1
.set SHELL_OFFER, .-shell_offer

# ---- messages ----
# rdi: a whole message: Xwayland gets it as it is
leaf w_pass
    push rdi
    movzx ecx, word ptr [rdi+6]
    add rcx, [w_out_len]
    cmp rcx, W_ROOM
    jbe 1f
    mov rdi, -1
    call w_flush
1:  pop rsi
    movzx ecx, word ptr [rsi+6]
    mov rdi, [w_out_len]
    add [w_out_len], rcx
    add rdi, offset w_out
    rep movsb
    ret
# (what the desktop has said, see wl.inc)
leaf to_x
    lea rdi, [rdx-8]
    jmp w_pass
# with a descriptor
fn to_x_fd, 1
    lea rdi, [rdx-8]
    call w_pass
    call wl_take_fd
    mov ebx, eax
    inv w_flush, rbx
    cmp ebx, -1
    je 9f
    mov edi, ebx
    call sys_close
9:  done
# rdi: a descriptor that goes with what is on its way, or -1
fn w_flush
    mov rcx, rdi
    inv send_all, [w_fd], "offset w_out", [w_out_len]
    jyes 1f
    mov qword ptr [quit], 1
1:  mov qword ptr [w_out_len], 0
    done

# rbx: a message of Xwayland's that comes with a descriptor
fn pass_fd
    inv wl_pass, rbx
    mov edi, offset w_fds
    call take_fd
    mov r12d, eax
    movsxd rdi, eax
    call wl_flush
    cmp r12d, -1
    je 9f
    mov edi, r12d
    call sys_close
9:  done

# Reads what Xwayland says. → yes as long as it is there
fn w_read
    mov rax, [w_in_len]
    mov edx, W_ROOM
    sub rdx, rax
    lea rsi, [w_in+rax]
    inv receive, [w_fd], , , "offset w_fds"
    test rax, rax
    jz 9f
    js 8f
    add [w_in_len], rax
    xor r12d, r12d
1:  mov rax, [w_in_len]
    sub rax, r12
    cmp rax, 8
    jb 6f
    lea rbx, [w_in+r12]
    movzx r13d, word ptr [rbx+6]
    cmp r13d, 8
    jb 8f
    cmp r13, rax
    ja 6f
    add r12, r13
    call x_asks
    jmp 1b
6:  mov rcx, [w_in_len]
    sub rcx, r12
    mov [w_in_len], rcx
    lea rsi, [w_in+r12]
    mov edi, offset w_in
    rep movsb
9:  yes
8:  mov qword ptr [quit], 1
    no

# rbx: a message of Xwayland's. Whoever sees to it gets that too, r12: the object, r13: what we keep about it.
fn x_asks
    mov r12d, [rbx]
    cmp r12d, OWN_IDS
    jae 8f
    movzx eax, byte ptr [id_kinds+r12]
    test eax, eax
    jz 9f                           # it is gone already
    lea eax, [rax+rax*2]
    lea r14, [kind_tab+rax*8]
    movzx eax, word ptr [rbx+4]
    cmp rax, [r14+16]
    jae 8f
    shl eax, 4
    add rax, [r14+8]
    mov r14, rax
    mov eax, r12d
    shl eax, 4
    mov r13, [objects+rax+8]
    mov esi, [r14+8]
    test esi, esi
    jz 1f
    mov edi, [rbx+8]
    call new_object
1:  test dword ptr [r14+12], DIES
    jz 2f
    mov byte ptr [id_kinds+r12], 0
2:  mov rax, [r14]
    test rax, rax
    jz 8f
    call rax
    done
8:  inv wl_pass, rbx
9:  done
leaf ask_nothing
    ret
# edi: the number of a new object of Xwayland's, esi: what it is. Nothing is kept about it yet.
leaf new_object
    cmp edi, OWN_IDS
    jae 9f
    mov [id_kinds+rdi], sil
    lea eax, [rsi+rsi*2]
    mov rax, [kind_tab+rax*8]
    shl edi, 4
    mov [objects+rdi], rax
    mov qword ptr [objects+rdi+8], 0
    ret
9:  lit rdi, rsi, "app-manager-asm-scale: too many objects\n"
    jmp die
# An object of Xwayland's is gone (rdx: which). As long as there were none of its, it was one of ours that filled its place.
fn object_gone
    mov eax, [rdx]
    mov [last_gone], eax
    mov ecx, eax
    shl ecx, 4
    mov qword ptr [objects+rcx], 0
    cmp byte ptr [passed], 0
    je 9f
    mov byte ptr [id_kinds+rax], 0
    lea rdi, [rdx-8]
    call w_pass
9:  done

# ---- what there is ----
# bind: a number, the name of the interface, a version, the new object
fn ask_bind
    mov r14d, [rbx+12]
    lea r15, [rbx+16]               # the name
    lea eax, [r14+3]
    and eax, -4
    lea r13, [r15+rax]              # the version and the object
    dec r14d
    mov r12d, offset offered
1:  mov rdx, [r12]
    test rdx, rdx
    jz 9f
    inv str_eq, r15, r14, , [r12+8]
    jyes 2f
    add r12, 24
    jmp 1b
2:  mov edi, [r13+4]
    mov esi, [r12+16]
    call new_object
    mov eax, [r12+16]
    cmp eax, K_SHELL
    je 9f
    cmp eax, K_SEAT
    jne 3f
    cmp qword ptr [x_seat], 0
    jne 8f
    mov eax, [r13+4]
    mov [x_seat], eax
    jmp 8f
3:  cmp eax, K_OUTPUT
    jne 8f
    # a screen
    mov edi, offset outs
    mov ecx, OUTS
4:  cmp dword ptr [rdi+O_ID], 0
    je 5f
    add rdi, O_BYTES
    dec ecx
    jnz 4b
    jmp 8f
5:  mov rdx, rdi
    mov ecx, O_BYTES/8
    xor eax, eax
    rep stosq
    mov eax, [r13+4]
    mov [rdx+O_ID], eax
    mov ecx, [rbx+8]
    mov [rdx+O_NAME], ecx
    shl eax, 4
    mov [objects+rax+8], rdx
8:  inv wl_pass, rbx
9:  done

fn registry_tells
    mov rbx, rdx
    mov r12d, ecx
    test esi, esi
    jnz 5f
    # something is there: is it for Xwayland?
    mov r14d, [rbx+4]
    dec r14d
    mov r13d, offset offered
1:  cmp r13, offset offered_here
    jae 9f
    lea rdi, [rbx+8]
    inv str_eq, , r14, [r13], [r13+8]
    jyes 2f
    add r13, 24
    jmp 1b
2:  lea rdi, [rbx-8]
    call w_pass
    cmp qword ptr [r13+16], K_COMPOSITOR
    jne 9f
    # with it, what we add
    mov edi, offset said
    mov esi, offset shell_offer
    mov ecx, SHELL_OFFER
    rep movsb
    mov [said], r12d
    mov dword ptr [said+4], SHELL_OFFER<<16
    mov edi, offset said
    call w_pass
9:  done
5:  # something is gone
    lea rdi, [rbx-8]
    call w_pass
    mov eax, [rbx]
    mov edi, offset outs
    mov ecx, OUTS
6:  cmp [rdi+O_NAME], eax
    jne 7f
    cmp dword ptr [rdi+O_ID], 0
    jne out_gone
7:  add rdi, O_BYTES
    dec ecx
    jnz 6b
    done
out_gone:
    mov dword ptr [rdi+O_KNOWN], 0
    mov dword ptr [rdi+O_SCALE], 0
    mov dword ptr [rdi+O_W], 0
    mov dword ptr [rdi+O_NAME], -1
    call surfaces_leave
    call corner_moves
    call scale_again
    done
.section .bss
.balign 8
said: .skip 64

# ---- screens ----
fn output_tells
    mov rbx, rdi
    mov r12, rdx
    test rbx, rbx
    jz 8f
    cmp esi, 1
    jb 1f
    je 2f
    cmp esi, 3
    je 3f
    cmp esi, 4
    je 4f
8:  lea rdi, [r12-8]
    call w_pass
9:  done
1:  # where it is, and what it is made of
    mov eax, [r12]
    mov [rbx+O_X], eax
    mov eax, [r12+4]
    mov [rbx+O_Y], eax
    movzx ecx, word ptr [r12-2]
    cmp ecx, O_BYTES-O_SAID
    ja 8b
    mov [rbx+O_SAID_LEN], ecx
    mov dword ptr [rbx+O_KNOWN], 1
    lea rdi, [rbx+O_SAID]
    lea rsi, [r12-8]
    rep movsb
    call corner_moves
    jyes 11f
    inv out_place, rbx
11: done
2:  # its size
    test dword ptr [r12], 1         # the present one
    jz 8b
    mov rax, [r12+4]
    mov [rbx+O_W], rax
    jmp 8b
3:  # its scale in whole numbers: only of use when there is nothing better
    cmp dword ptr [w_fractional], 0
    jne 9b
    mov eax, [r12]
    imul eax, eax, 120
    mov [rbx+O_SCALE], eax
    call scale_again
    inv surfaces_scale, rbx
    jmp 8b
4:  # its name
    mov ecx, [r12]
    dec ecx
    cmp ecx, 64
    ja 8b
    mov [rbx+O_LABEL_LEN], ecx
    lea rdi, [rbx+O_LABEL]
    lea rsi, [r12+4]
    rep movsb
    mov qword ptr [names_old], 1
    jmp 8b
# rdi: a screen: tells Xwayland and its windows where it is. Xwayland's screens begin at 0, 0, wherever the desktop's do.
fn out_place
    mov rbx, rdi
    mov ecx, [rbx+O_SAID_LEN]
    lea rsi, [rbx+O_SAID]
    mov edi, offset moved
    rep movsb
    mov eax, [rbx+O_X]
    sub eax, [least_x]
    mov [moved+8], eax
    mov eax, [rbx+O_Y]
    sub eax, [least_y]
    mov [moved+12], eax
    mov edi, offset moved
    call w_pass
    inv windows_offset, rbx
    done
.section .bss
.balign 8
moved: .skip O_BYTES
# → yes if the corner of all screens has changed, and then all of them have been told
fn corner_moves
    mov eax, 0x7fffffff
    mov edx, eax
    mov ebx, offset outs
1:  cmp dword ptr [rbx+O_KNOWN], 0
    je 2f
    cmp [rbx+O_X], eax
    cmovl eax, [rbx+O_X]
    cmp [rbx+O_Y], edx
    cmovl edx, [rbx+O_Y]
2:  add rbx, O_BYTES
    cmp rbx, offset outs+OUTS*O_BYTES
    jb 1b
    cmp eax, 0x7fffffff
    je 9f
    cmp eax, [least_x]
    jne 3f
    cmp edx, [least_y]
    je 9f
3:  mov [least_x], eax
    mov [least_y], edx
    mov ebx, offset outs
4:  cmp dword ptr [rbx+O_KNOWN], 0
    je 5f
    inv out_place, rbx
    mov eax, [rbx+O_ID]
    mov [said], eax
    mov dword ptr [said+4], 8<<16|2 # done
    mov edi, offset said
    call w_pass
5:  add rbx, O_BYTES
    cmp rbx, offset outs+OUTS*O_BYTES
    jb 4b
    yes
9:  no
# The scale new windows begin with: the smallest of the screens'
fn scale_again
    mov ebx, offset outs
    xor eax, eax
1:  mov ecx, [rbx+O_SCALE]
    test ecx, ecx
    jz 2f
    test eax, eax
    jz 11f
    cmp ecx, eax
    jae 2f
11: mov eax, ecx
2:  add rbx, O_BYTES
    cmp rbx, offset outs+OUTS*O_BYTES
    jb 1b
    test eax, eax
    jz 9f
    mov [cur_scale], rax
9:  done

fn ask_out_gone
    test r13, r13
    jz 1f
    mov dword ptr [r13+O_ID], 0
1:  inv wl_pass, rbx
    done

fn feedback_tells
    cmp esi, 1
    jne 1f
    call to_x_fd
    done
1:  call to_x
    done

# ---- pictures: their size is kept with them, width first ----
fn ask_shm_buffer                   # id, offset, width, height, stride, format
    mov rcx, [rbx+16]
    call buffer_size
    inv wl_pass, rbx
    done
fn ask_dma_buffer                   # id, width, height, format, flags
    mov rcx, [rbx+12]
    call buffer_size
    inv wl_pass, rbx
    done
fn ask_drm_buffer                   # id, name, width, height, …
    mov rcx, [rbx+16]
    call buffer_size
    inv wl_pass, rbx
    done
fn ask_prime_buffer                 # id, a descriptor, width, height, …
    mov rcx, [rbx+12]
    call buffer_size
    call pass_fd
    done
leaf buffer_size
    mov eax, [rbx+8]
    shl eax, 4
    mov [objects+rax+8], rcx
    ret

# ---- the areas a window takes the pointer in: in units of the desktop, so that they cover at least as much ----
fn ask_region                       # x, y, width, height
    mov r14d, [cur_scale]
    lea r12, [rbx+8]
    call region_side
    add r12, 4
    call region_side
    inv wl_pass, rbx
    done
leaf region_side                    # [r12], [r12+8]: from and how much
    movsxd r8, dword ptr [r12]
    movsxd r9, dword ptr [r12+8]
    add r9, r8
    imul rax, r8, 120
    cqo
    idiv r14
    test rdx, rdx
    jns 1f
    dec rax
1:  mov r8, rax
    mov [r12], eax
    imul rax, r9, 120
    cqo
    idiv r14
    test rdx, rdx
    jle 2f
    inc rax
2:  sub rax, r8
    mov ecx, 0x7fffffff
    cmp rax, rcx
    cmova rax, rcx
    mov [r12+8], eax
    ret

# ---- the two objects only we have ----
fn ask_unshell
    # nobody else will say that it is gone
    mov dword ptr [said], 1
    mov dword ptr [said+4], 12<<16|1
    mov [said+8], r12d
    mov edi, offset said
    call w_pass
    done
fn ask_link                         # id, surface
    mov eax, [rbx+12]
    cmp eax, OWN_IDS
    jae 9f
    cmp byte ptr [id_kinds+rax], K_SURFACE
    jne 9f
    shl eax, 4
    mov rax, [objects+rax+8]
    mov ecx, [rbx+8]
    shl ecx, 4
    mov [objects+rcx+8], rax
9:  done
fn ask_serial                       # low, high
    test r13, r13
    jz 9f
    mov rax, [rbx+8]
    mov [r13+S_LO], rax
    mov dword ptr [r13+S_LINKED], 1
    inv surface_find, r13
9:  done

# ---- starting it ----
.section .rodata
xw_name: .asciz "Xwayland"
xw_words: .quad xw_name, 1f, 2f, 3f, 4f, xw_wm, 5f, xw_ready, 0
1: .asciz "-rootless"
2: .asciz "-noreset"                # or it starts over when its last program has left
3: .asciz "-force-xrandr-emulation"
4: .asciz "-wm"
5: .asciz "-displayfd"
nowhere: .asciz "/dev/null"
.section .bss
.balign 8
xw_wm: .skip 16
xw_ready: .skip 16
xw_socket: .skip 32
xw_env: .skip 8*1024

# rdi: 8 bytes for two descriptors → yes if they are connected to each other
leaf pair_of
    mov r10, rdi
    mov edi, 1
    mov esi, 0x80001                # a stream, closed in programs that are started
    xor edx, edx
    sys 53                          # socketpair
    test rax, rax
    sete al
    movzx eax, al
    test eax, eax
    ret
# edi: a number, rsi: where to → a word of a command line
fn number_word
    mov r12, rsi
    mov ebx, edi
    call sb_begin
    mov edi, ebx
    call sb_num
    call sb_end
    mov rcx, rdx
    mov rsi, rax
    mov rdi, r12
    rep movsb
    mov byte ptr [rdi], 0
    done

# → yes when it is on its way
fn xwayland_start, 3
    lea rdi, [rbp+v0]               # what windows look like
    call pair_of
    jno 9f
    lea rdi, [rbp+v1]               # what they are
    call pair_of
    jno 9f
    lea rdi, [rbp+v2]
    mov esi, 0x80000
    sys 293                         # pipe2: when it is ready
    test rax, rax
    js 9f
    mov eax, [rbp+v0]
    mov [w_fd], eax
    mov eax, [rbp+v1]
    mov [x_fd], eax
    mov eax, [rbp+v2]
    mov [ready_fd], eax
    inv number_word, [rbp+v1+4], "offset xw_wm"
    inv number_word, [rbp+v2+4], "offset xw_ready"
    mov rax, 0x5f444e414c594157     # WAYLAND_
    mov [xw_socket], rax
    mov rax, 0x3d54454b434f53       # SOCKET=
    mov [xw_socket+8], rax
    inv number_word, [rbp+v0+4], "offset xw_socket+15"
    # its variables: ours, and that one
    mov rsi, [env_at]
    mov edi, offset xw_env
    mov qword ptr [rdi], offset xw_socket
    add rdi, 8
    mov ecx, 1022
1:  lodsq
    test rax, rax
    jz 2f
    mov rdx, 0x5f444e414c594157
    cmp [rax], rdx
    jne 11f
    cmp dword ptr [rax+8], 0x4b434f53
    je 1b
11: stosq
    dec ecx
    jnz 1b
2:  mov qword ptr [rdi], 0
    call getpid
    mov r14d, eax
    call fork
    test eax, eax
    js 9f
    jnz 5f
    # in the new process: it ends with us
    mov edi, 1                      # PR_SET_PDEATHSIG
    mov esi, 15
    sys 157
    sys 110                         # getppid
    cmp eax, r14d
    jne 4f
    mov edi, [rbp+v0+4]
    call keep_open
    mov edi, [rbp+v1+4]
    call keep_open
    mov edi, [rbp+v2+4]
    call keep_open
    mov edi, offset nowhere
    mov esi, 2
    xor edx, edx
    sys 2
    mov ebx, eax
    xor r13d, r13d
3:  mov edi, ebx
    mov esi, r13d
    sys 33                          # dup2
    inc r13d
    cmp r13d, 3
    jb 3b
    inv find_program, "offset xw_name", 8
    test rdx, rdx
    jz 4f
    inv cz, rax, rdx
    mov rdi, rax
    mov esi, offset xw_words
    mov edx, offset xw_env
    sys 59
4:  mov edi, 127
    call exit
5:  mov [xw_pid], eax
    mov edi, [rbp+v0+4]
    call sys_close
    mov edi, [rbp+v1+4]
    call sys_close
    mov edi, [rbp+v2+4]
    call sys_close
    yes
9:  no
leaf keep_open
    mov esi, 2                      # F_SETFD
    xor edx, edx
    sys 72
    ret

# The numbers of Xwayland's objects have to be free at the desktop, and it only gives them out in order: each is used once, for a question
# that is answered at once. (Not too many at a time: it gives up on programs that do not listen.)
fn ids_fill
    mov ebx, 2
1:  mov r12d, 2048
2:  req 1, 0, ebx
    inc ebx
    cmp ebx, OWN_IDS
    jae 3f
    dec r12d
    jnz 2b
3:  mov rdi, -1
    call wl_flush
    lea r12d, [rbx-1]
4:  cmp qword ptr [quit], 0
    jne 9f
    call wl_wait
    cmp [last_gone], r12d
    jne 4b
    cmp ebx, OWN_IDS
    jb 1b
    mov dword ptr [next_id], OWN_IDS
    mov byte ptr [passed], 1
9:  done

# What of the desktop's we use ourselves
.section .bss
.balign 8
.globl w_subs, w_primary, base_version
w_subs: .skip 8
w_primary: .skip 8
base_version: .skip 8
.section .rodata
.balign 8
layer_wants:
    wanted "wl_compositor", 6, w_compositor, wl_nobody
    wanted "wl_subcompositor", 1, w_subs, wl_nobody
    wanted "wl_shm", 1, w_shm, wl_nobody
    wanted "xdg_wm_base", 6, w_base, base_says, base_version
    wanted "wp_viewporter", 1, w_views, wl_nobody
    wanted "wp_fractional_scale_manager_v1", 1, w_fractional, wl_nobody
    wanted "xdg_activation_v1", 1, w_activation, wl_nobody
    wanted "wl_data_device_manager", 3, w_data, wl_nobody
    wanted "zwp_primary_selection_device_manager_v1", 1, w_primary, wl_nobody
    .quad 0

# rdi: words: what programs shall draw at, in percent, and perhaps the scale of the screen, such as 1.25. Returns when Xwayland has ended.
fn layer_run, 8
    mov rbx, rdi
    # it ends with the one that started it
    mov edi, 1
    mov esi, 15
    sys 157
    sys 110
    cmp eax, 1
    je 9f
    call ignore_pipes
    mov qword ptr [l_scale], 1000
    mov qword ptr [cur_scale], 120
    mov rdi, [rbx]
    test rdi, rdi
    jz 1f
    call word_scale
    xor edx, edx
    mov ecx, 100
    div rcx
    mov [l_scale], rax
    mov rdi, [rbx+8]
    test rdi, rdi
    jz 1f
    call word_scale
    mov [screen_given], rax
    imul eax, eax, 120
    add eax, 500
    xor edx, edx
    mov ecx, 1000
    div ecx
    mov [cur_scale], rax
1:  mov byte ptr [w_display], ':'
    mov qword ptr [w_display_got], 1
    call xwayland_start
    jno 9f
    call looks_begin
    mov qword ptr [first_own], OWN_IDS
    mov qword ptr [others_gone], offset object_gone
    call wl_connect
    jno 9f
    call ids_fill
    mov qword ptr [wl_wants], offset layer_wants
    call wl_registry_get
    call wl_roundtrip
    cmp dword ptr [w_compositor], 0
    je 9f
    cmp dword ptr [w_base], 0
    je 9f
    cmp dword ptr [w_views], 0
    je 9f
    cmp dword ptr [w_shm], 0
    je 9f
    # Xwayland may begin
    inv new_object, 1, K_DISPLAY
2:  cmp qword ptr [quit], 0
    jne 9f
    mov rdi, -1
    call w_flush
    mov rdi, -1
    call wl_flush
    mov edi, 1
    call layer_wait
    cmp qword ptr [w_display_len], 0
    je 2b
    call xwm_begin
    jno 9f
    call looks_end
    call clips_begin
    call x_flush
    # everything is in place: whoever waits is told where
    inv write_all, 1, "offset w_display", [w_display_len]
3:  cmp qword ptr [quit], 0
    jne 9f
    call x_events
    call layer_later
    call x_queued                   # (while it waited for an answer)
    jnz 3b
    mov rdi, -1
    call w_flush
    mov rdi, -1
    call wl_flush
    call x_flush
    mov edi, 0
    call layer_wait
    jmp 3b
9:  done
.section .bss
.balign 8
.globl screen_given
screen_given: .skip 8

# rdi: a word such as `1.25` → rax: a thousand times that
fn word_scale
    mov rbx, rdi
    call len0
    inv parse_decimal, rbx, rax
    mov eax, 1000
    jno 1f
    cvtsi2sd xmm1, eax
    mulsd xmm0, xmm1
    cvtsd2si rax, xmm0
1:  done

# What Xwayland says when it is ready: the number of its screen
fn ready_read, 3
    lea rsi, [rbp+v2]
    mov edi, [ready_fd]
    mov edx, 16
    call sys_read
    test rax, rax
    jle 8f
    lea rsi, [rbp+v2]
    mov edi, offset w_display
    add rdi, [w_display_got]
    add [w_display_got], rax
    cmp qword ptr [w_display_got], 24
    ja 8f
    mov ecx, eax
    rep movsb
    cmp byte ptr [rdi-1], 10
    jne 9f
    mov rax, [w_display_got]
    mov [w_display_len], rax
9:  done
8:  mov qword ptr [quit], 1
    done
