# Managing the windows of X: what they are called and want to be, and what their programs ask for.
.include "macros.inc"
.include "layer.inc"


.set EV_MASK, 8191

.section .bss
.balign 16
now: .skip 32                       # the event that is seen to
.globl wm_window, op_randr, op_fixes, ev_fixes, names_old, op_render
wm_window: .skip 8
op_randr: .skip 8
ev_randr: .skip 8
op_fixes: .skip 8
ev_fixes: .skip 8
op_ids: .skip 8                     # which process a window belongs to
op_render: .skip 8
names_old: .skip 8                  # the screens have to be found again in what X calls them
active: .skip 8                     # the window with the keyboard
primary: .skip 8
free_wins: .skip 8
no_functions: .skip 8               # of the window that is looked at: nothing can be done with it
types: .skip 4*12
type_count: .skip 8
.set PIDS, 256
pids: .skip 4*PIDS                  # processes whose permission to come up in front was used
pid_count: .skip 8

.section .text
# ---- beginning ----
# → yes when windows are ours to manage
fn xwm_begin
    call x_open
    jno 9f
    lit rdi, rsi, "Composite"
    call x_extension
    test eax, eax
    jz 9f
    mov ebx, eax
    xr ebx, 0, 0, 4
    xr ebx, 2, [x_root], 1          # what windows look like is for us, not for the screen
    xr 2, 0, [x_root], 0x800, 0x1C0000
    lit rdi, rsi, "RANDR"
    call x_extension
    mov [op_randr], eax
    mov [ev_randr], edx
    test eax, eax
    jz 1f
    xr [op_randr], 0, 1, 5
    xr [op_randr], 4, [x_root], 64
    mov qword ptr [names_old], 1
1:  lit rdi, rsi, "XFIXES"
    call x_extension
    mov [op_fixes], eax
    mov [ev_fixes], edx
    test eax, eax
    jz 2f
    xr [op_fixes], 0, 5, 0
2:  lit rdi, rsi, "X-Resource"
    call x_extension
    mov [op_ids], eax
    test eax, eax
    jz 3f
    xr [op_ids], 0, 0x0201
3:  lit rdi, rsi, "RENDER"
    call x_extension
    mov [op_render], eax
    # the window that says that there is a window manager
    call window_blank
    mov [wm_window], eax
    mov r12d, eax
    inv x_set_prop, [x_root], [atoms+A_NET_SUPPORTING_WM_CHECK], X_WINDOW, 32, "offset wm_window", 1
    inv x_set_prop, r12, [atoms+A_NET_SUPPORTING_WM_CHECK], X_WINDOW, 32, "offset wm_window", 1
    # (some programs only draw their own title bars on desktops they know)
    lit r8, r9, "GNOME Shell"
    inv x_set_prop, r12, [atoms+A_NET_WM_NAME], [atoms+AUTF8_STRING], 8
    inv x_set_prop, [x_root], [atoms+A_NET_ACTIVE_WINDOW], X_WINDOW, 32, "offset active", 1
    mov edi, offset types
    .irp each, A_NET_ACTIVE_WINDOW, A_MOTIF_WM_HINTS, A_NET_WM_STATE, A_NET_WM_STATE_FULLSCREEN, A_NET_WM_MOVERESIZE, A_NET_WM_STATE_MAXIMIZED_VERT, A_NET_WM_STATE_MAXIMIZED_HORZ
    mov eax, [atoms+\each]
    stosd
    .endr
    inv x_set_prop, [x_root], [atoms+A_NET_SUPPORTED], X_ATOM, 32, "offset types", 7
    xr 22, 0, r12d, [atoms+AWM_S0], 0
    xr 22, 0, r12d, [atoms+A_NET_WM_CM_S0], 0
    yes
9:  no
# → eax: a new window that nobody sees
fn window_blank
    call x_id
    mov ebx, eax
    xr 1, 0, ebx, [x_root], 0, 0x00010001, 0x00020000, 0, 0
    mov eax, ebx
    done

# ---- windows ----
# edi: a number of X → rax: what is known about that window, or 0
leaf window_of
    mov rax, [wins]
1:  test rax, rax
    jz 2f
    cmp [rax+W_ID], edi
    je 2f
    mov rax, [rax+W_NEXT]
    jmp 1b
2:  ret
# edi: its number, rsi: four 16 bit numbers: where it is and how large, edx: whether it does not want to be managed
fn window_new
    mov r12d, edi
    mov r13, rsi
    mov r14d, edx
    call window_of
    test rax, rax
    jz 1f
    inv window_gone, rax
1:  mov rbx, [free_wins]
    test rbx, rbx
    jz 2f
    mov rax, [rbx+W_NEXT]
    mov [free_wins], rax
    jmp 3f
2:  mov edi, W_BYTES
    call alloc
    mov rbx, rax
3:  mov rdi, rbx
    mov ecx, W_BYTES/8
    xor eax, eax
    rep stosq
    mov rax, [wins]
    mov [rbx+W_NEXT], rax
    mov [wins], rbx
    mov [rbx+W_ID], r12d
    mov dword ptr [rbx+W_CLASS_LEN], -1
    lea rdi, [rbx+W_X]
    mov rsi, r13
    call sizes_read
    mov [rbx+W_FREE], r14d
    mov eax, TOPLEVEL
    mov ecx, POPUP
    test r14d, r14d
    cmovnz eax, ecx
    mov [rbx+W_KIND], eax
    done
# rsi: four 16 bit numbers → rdi: as four of 32 bits
leaf sizes_read
    movsx eax, word ptr [rsi]
    mov [rdi], eax
    movsx eax, word ptr [rsi+2]
    mov [rdi+4], eax
    movzx eax, word ptr [rsi+4]
    mov [rdi+8], eax
    movzx eax, word ptr [rsi+6]
    mov [rdi+12], eax
    ret
# rdi: a window: it is not there any more, or none of ours
fn window_gone
    mov rbx, rdi
    call window_hidden
    mov rdi, [rbx+W_SURF]
    test rdi, rdi
    jz 1f
    mov qword ptr [rdi+S_WIN], 0
1:  inv activate_forget, rbx
    mov eax, offset wins
2:  mov rcx, [rax]
    test rcx, rcx
    jz 9f
    cmp rcx, rbx
    je 3f
    lea rax, [rcx+W_NEXT]
    jmp 2b
3:  mov rcx, [rbx+W_NEXT]
    mov [rax], rcx
    mov rax, [free_wins]
    mov [rbx+W_NEXT], rax
    mov [free_wins], rbx
9:  done
# rdi: a window that is not shown any more
fn window_hidden
    mov rbx, rdi
    mov dword ptr [rbx+W_MAPPED], 0
    xor eax, eax
    .irp each, last_focused, last_hovered, to_focus
    cmp [\each], rbx
    jne 1f
    mov [\each], rax
1:
    .endr
    mov rdi, [rbx+W_SURF]
    test rdi, rdi
    jz 9f
    call role_end
9:  done

# rdi: a window: X puts it where we have written down
fn window_place
    mov rbx, rdi
    xr 12, 0, [rbx+W_ID], 15, [rbx+W_X], [rbx+W_Y], [rbx+W_W], [rbx+W_H]
    done
# rdi: a window, esi: FULLSCREEN, MAXIMIZED
fn state_set, 2
    lea r8, [rbp+v1]
    xor r9d, r9d
    test esi, FULLSCREEN
    jz 1f
    mov eax, [atoms+A_NET_WM_STATE_FULLSCREEN]
    mov [r8+r9*4], eax
    inc r9d
1:  test esi, MAXIMIZED
    jz 2f
    mov eax, [atoms+A_NET_WM_STATE_MAXIMIZED_VERT]
    mov [r8+r9*4], eax
    mov eax, [atoms+A_NET_WM_STATE_MAXIMIZED_HORZ]
    mov [r8+r9*4+4], eax
    add r9d, 2
2:  mov edi, [rdi+W_ID]
    inv x_set_prop, , [atoms+A_NET_WM_STATE], X_ATOM, 32
    done
# edi: a window's number, esi: 0 withdrawn, 1 shown: for its program to read
fn wm_state, 1
    mov [rbp+v0], rsi
    lea r8, [rbp+v0]
    inv x_set_prop, , [atoms+AWM_STATE], [atoms+AWM_STATE], 32, , 2
    done
# edi: a window's number, esi: something it said it wants to be told: tells it
fn window_tell
    mov ebx, edi
    mov r12d, esi
    xr_begin 25
    .irp each, ebx, 0, 33|32<<8, ebx, [atoms+AWM_PROTOCOLS], r12d, 0, 0, 0, 0
    mov edi, \each
    call x_num
    .endr
    xr_end
    done
# rdi: a window: the user wants it to close
fn window_close
    mov rbx, rdi
    cmp dword ptr [rbx+W_DELETES], 0
    je 1f
    inv window_tell, [rbx+W_ID], [atoms+AWM_DELETE_WINDOW]
    jmp 2f
1:  xr 113, 0, [rbx+W_ID]
2:  xor eax, eax
    cmp [last_focused], rbx
    jne 3f
    mov [last_focused], rax
3:  cmp [last_hovered], rbx
    jne 9f
    mov [last_hovered], rax
9:  done

# ---- the keyboard ----
# After everything else: the window that has come to the front gets it
fn focus_later
    mov rbx, [to_focus]
    mov r12, [unfocus]
    mov qword ptr [to_focus], 0
    mov qword ptr [unfocus], 0
    test rbx, rbx
    jnz 1f
    test r12, r12
    jz 9f
    inv focus_set, 0
9:  done
1:  # some want to be told, to give it to one of their parts
    cmp dword ptr [rbx+W_TAKES], 0
    je 2f
    inv window_tell, [rbx+W_ID], [atoms+AWM_TAKE_FOCUS]
    cmp qword ptr [to_focus_popup], 0
    jne 9b
2:  cmp qword ptr [to_focus_popup], 0
    jne 3f
    mov [last_focused], rbx
3:  inv focus_set, rbx
    done
# rdi: a window, or 0
fn focus_set, 1
    mov rbx, rdi
    xor r12d, r12d
    test rbx, rbx
    jz 1f
    mov r12d, [rbx+W_ID]
1:  xr 42, 0, r12d, 0
    mov [active], r12d
    inv x_set_prop, [x_root], [atoms+A_NET_ACTIVE_WINDOW], X_WINDOW, 32, "offset active", 1
    test rbx, rbx
    jz 9f
    inv wm_state, r12, 1
    inv primary_set, rbx
9:  done
# rdi: a window: the screen it is on is the first one, which is where many programs open the next
fn primary_set
    cmp dword ptr [op_randr], 0
    je 9f
    mov rax, [rdi+W_SURF]
    test rax, rax
    jz 9f
    mov rax, [rax+S_OUT]
    test rax, rax
    jz 9f
    mov eax, [rax+O_RANDR]
    test eax, eax
    jz 9f
    cmp [primary], eax
    je 9f
    mov [primary], eax
    mov ecx, [rdi+W_ID]
    xr [op_randr], 30, ecx, eax
9:  done
# Which of X's screens is which
fn screens_name, 2
    mov qword ptr [names_old], 0
    cmp dword ptr [op_randr], 0
    je 9f
    xr [op_randr], 8, [x_root]
    mov edi, eax
    call x_reply
    jz 9f
    movzx ecx, word ptr [rax+16]    # (parts that show something, which come first)
    movzx r12d, word ptr [rax+18]
    cmp r12d, OUTS
    jbe 1f
    mov r12d, OUTS
1:  mov edx, [rax+12]
    mov [rbp+v0], edx
    lea rsi, [rax+rcx*4+32]
    mov edi, offset rr_outs
    mov ecx, r12d
    rep movsd
    xor ebx, ebx
2:  cmp ebx, r12d
    jae 9f
    mov r13d, [rr_outs+rbx*4]
    inc ebx
    xr [op_randr], 9, r13d, [rbp+v0]
    mov edi, eax
    call x_reply
    jz 2b
    movzx ecx, word ptr [rax+26]
    movzx edx, word ptr [rax+28]
    add ecx, edx
    movzx edx, word ptr [rax+32]
    add ecx, edx
    lea r14, [rax+rcx*4+36]
    movzx r15d, word ptr [rax+34]
    mov ecx, offset outs
3:  cmp dword ptr [rcx+O_ID], 0
    je 4f
    cmp [rcx+O_LABEL_LEN], r15d
    jne 4f
    push rcx
    push rcx
    lea rdx, [rcx+O_LABEL]
    inv str_eq, r14, r15, , r15
    pop rcx
    pop rcx
    jno 4f
    mov [rcx+O_RANDR], r13d
4:  add rcx, O_BYTES
    cmp rcx, offset outs+OUTS*O_BYTES
    jb 3b
    jmp 2b
9:  done
.section .bss
rr_outs: .skip OUTS*4

# ---- what a program says about its window ----
.section .text
# Everything, before it is shown. rbx: window → yes if it is still there
fn window_read, 14
    .set wr_net, v0
    .set wr_name, v1
    .set wr_class, v2
    .set wr_sizes, v3
    .set wr_tells, v4
    .set wr_motif, v5
    .set wr_hints, v6
    .set wr_for, v7
    .set wr_self, v8
    .set wr_types, v9
    .set wr_state, v10
    .set wr_pid, v11
    mov r12d, [rbx+W_ID]
    # (asked for together, which saves the waiting between them)
    inv x_ask_prop, r12, [atoms+A_NET_WM_NAME], [atoms+AUTF8_STRING], 256
    mov [rbp+wr_net], eax
    inv x_ask_prop, r12, X_WM_NAME, 0, 256
    mov [rbp+wr_name], eax
    inv x_ask_prop, r12, X_WM_CLASS, X_STRING, 256
    mov [rbp+wr_class], eax
    inv x_ask_prop, r12, X_WM_NORMAL_HINTS, X_WM_SIZE_HINTS, 18
    mov [rbp+wr_sizes], eax
    inv x_ask_prop, r12, [atoms+AWM_PROTOCOLS], X_ATOM, 32
    mov [rbp+wr_tells], eax
    inv x_ask_prop, r12, [atoms+A_MOTIF_WM_HINTS], [atoms+A_MOTIF_WM_HINTS], 5
    mov [rbp+wr_motif], eax
    inv x_ask_prop, r12, X_WM_HINTS, X_WM_HINTS, 9
    mov [rbp+wr_hints], eax
    inv x_ask_prop, r12, X_WM_TRANSIENT_FOR, X_WINDOW, 1
    mov [rbp+wr_for], eax
    xr 3, 0, r12d
    mov [rbp+wr_self], eax
    inv x_ask_prop, r12, [atoms+A_NET_WM_WINDOW_TYPE], X_ATOM, 12
    mov [rbp+wr_types], eax
    inv x_ask_prop, r12, [atoms+A_NET_WM_STATE], X_ATOM, 32
    mov [rbp+wr_state], eax
    mov dword ptr [rbp+wr_pid], 0
    mov eax, [op_ids]
    test eax, eax
    jz 1f
    xr [op_ids], 4, 1, r12d, 2
    mov [rbp+wr_pid], eax
1:  mov edi, [rbp+wr_net]
    call x_reply
    mov esi, 2
    call got_name
    mov edi, [rbp+wr_name]
    call x_reply
    mov esi, 1
    call got_name
    mov edi, [rbp+wr_class]
    call x_reply
    call got_class
    mov edi, [rbp+wr_sizes]
    call x_reply
    call got_sizes
    mov edi, [rbp+wr_tells]
    call x_reply
    call got_protocols
    mov qword ptr [no_functions], 0
    mov edi, [rbp+wr_motif]
    call x_reply
    call got_motif
    mov edi, [rbp+wr_hints]
    call x_reply
    call got_hints
    mov dword ptr [rbx+W_PARENT], 0
    mov edi, [rbp+wr_for]
    call x_reply
    jz 2f
    cmp dword ptr [rax+16], 0
    je 2f
    mov ecx, [rax+32]
    mov [rbx+W_PARENT], ecx
2:  mov edi, [rbp+wr_self]
    call x_reply
    jz 9f
    movzx ecx, byte ptr [rax+27]
    mov [rbx+W_FREE], ecx
    mov edi, [rbp+wr_types]
    call x_reply
    mov qword ptr [type_count], 0
    jz 3f
    mov ecx, [rax+16]
    cmp ecx, 12
    ja 3f
    mov [type_count], ecx
    lea rsi, [rax+32]
    mov edi, offset types
    rep movsd
3:  call kind_guess
    mov [rbx+W_KIND], eax
    # whether it is to start as large as the screen
    mov edi, [rbp+wr_state]
    call x_reply
    jz 5f
    mov ecx, [rax+16]
    xor edx, edx
4:  dec ecx
    js 41f
    mov esi, [rax+rcx*4+32]
    cmp esi, [atoms+A_NET_WM_STATE_MAXIMIZED_VERT]
    jne 11f
    or edx, 1
11: cmp esi, [atoms+A_NET_WM_STATE_MAXIMIZED_HORZ]
    jne 4b
    or edx, 2
    jmp 4b
41: xor eax, eax
    cmp edx, 3
    sete al
    mov [rbx+W_STARTMAX], eax
5:  mov edi, [rbp+wr_pid]
    test edi, edi
    jz 8f
    call x_reply
    jz 8f
    cmp dword ptr [rax+8], 0
    je 8f
    cmp dword ptr [rax+40], 4
    jb 8f
    mov edi, [rax+44]
    call token_read
8:  yes
9:  no

# rax: an answer with a name, or 0, esi: 1: the old kind of name, 2: the new one, which counts more, rbx: window
fn got_name
    test rax, rax
    jz 9f
    mov ecx, [rax+8]
    test ecx, ecx
    jz 9f                           # it has none
    cmp byte ptr [rax+1], 8
    jne 9f
    cmp [rbx+W_NAMED], esi
    ja 9f
    mov [rbx+W_NAMED], esi
    lea rsi, [rax+32]
    mov ecx, [rax+16]
    lea rdi, [rbx+W_TITLE]
    call text_take
    mov [rbx+W_TITLE_LEN], eax
9:  done
# rsi, ecx: bytes, rdi: where to: TEXTS bytes, up to the first zero → eax: how long it is. What is not UTF-8 is taken for Latin-1.
fn text_take
    mov r12, rsi
    mov r13, rdi
    xor r14d, r14d
1:  cmp r14d, ecx
    jae 2f
    cmp byte ptr [r12+r14], 0
    je 2f
    inc r14d
    jmp 1b
2:  # is it UTF-8?
    xor ecx, ecx
3:  cmp ecx, r14d
    jae 5f
    movzx eax, byte ptr [r12+rcx]
    inc ecx
    test al, 0x80
    jz 3b
    xor edx, edx
    cmp al, 0xc2
    jb 6f
    inc edx
    cmp al, 0xe0
    jb 4f
    inc edx
    cmp al, 0xf0
    jb 4f
    inc edx
    cmp al, 0xf5
    jae 6f
4:  cmp ecx, r14d
    jae 6f
    movzx eax, byte ptr [r12+rcx]
    and eax, 0xc0
    cmp eax, 0x80
    jne 6f
    inc ecx
    dec edx
    jnz 4b
    jmp 3b
5:  # (not cut within a letter)
    cmp r14d, TEXTS
    jbe 52f
    mov r14d, TEXTS
51: mov al, [r12+r14]
    and al, 0xc0
    cmp al, 0x80
    jne 52f
    dec r14d
    jmp 51b
52: mov rdi, r13
    mov rsi, r12
    mov ecx, r14d
    rep movsb
    mov eax, r14d
    done
6:  xor ecx, ecx
    mov rdi, r13
    lea r8, [r13+TEXTS-1]
7:  cmp ecx, r14d
    jae 8f
    cmp rdi, r8
    jae 8f
    movzx eax, byte ptr [r12+rcx]
    inc ecx
    cmp al, 0x80
    jae 71f
    stosb
    jmp 7b
71: mov dl, al
    shr al, 6
    or al, 0xc0
    stosb
    mov al, dl
    and al, 0x3f
    or al, 0x80
    stosb
    jmp 7b
8:  mov rax, rdi
    sub rax, r13
    done
# rax: an answer: two names, of which the second counts
fn got_class
    test rax, rax
    jz 9f
    cmp dword ptr [rax+8], X_STRING
    jne 9f
    lea rsi, [rax+32]
    mov ecx, [rax+16]
    # the second that is not empty, or the first
    mov r12, rsi
    add rcx, rsi
    xor r8d, r8d                    # the last one found
    xor r9d, r9d
    xor r10d, r10d
1:  cmp r12, rcx
    jae 3f
    mov rdx, r12
2:  cmp r12, rcx
    jae 21f
    cmp byte ptr [r12], 0
    je 21f
    inc r12
    jmp 2b
21: mov rax, r12
    sub rax, rdx
    inc r12
    test rax, rax
    jz 1b
    mov r8, rdx
    mov r9, rax
    inc r10d
    cmp r10d, 2
    jb 1b
3:  mov rsi, r8
    mov ecx, r9d
    lea rdi, [rbx+W_CLASS]
    call text_take
    mov [rbx+W_CLASS_LEN], eax
9:  done
# rax: an answer: which sizes it allows
leaf got_sizes
    test rax, rax
    jz 9f
    cmp dword ptr [rax+16], 9
    jb 9f
    mov ecx, [rax+32]
    shr ecx, 4
    and ecx, 3
    mov [rbx+W_HINTS], ecx
    movups xmm0, [rax+52]
    movups [rbx+W_MINW], xmm0
9:  ret
# rax: an answer: what it wants to be told
leaf got_protocols
    test rax, rax
    jz 9f
    xor edx, edx
    xor esi, esi
    mov ecx, [rax+16]
1:  dec ecx
    js 2f
    mov edi, [rax+rcx*4+32]
    cmp edi, [atoms+AWM_TAKE_FOCUS]
    jne 11f
    mov edx, 1
11: cmp edi, [atoms+AWM_DELETE_WINDOW]
    jne 1b
    mov esi, 1
    jmp 1b
2:  mov [rbx+W_TAKES], edx
    mov [rbx+W_DELETES], esi
9:  ret
# rax: an answer: flags, what can be done with it, and what is to be drawn around it
leaf got_motif
    test rax, rax
    jz 9f
    cmp dword ptr [rax+16], 3
    jb 9f
    mov ecx, [rax+32]
    test ecx, 1
    jz 1f
    test dword ptr [rax+36], 63
    jnz 1f
    mov qword ptr [no_functions], 1
1:  test ecx, 2
    jz 9f
    mov ecx, 1
    mov edx, 2
    test dword ptr [rax+40], 127
    cmovnz ecx, edx
    mov [rbx+W_DECOR], ecx
9:  ret
# rax: an answer: whether it takes the keyboard, and which window leads its group
leaf got_hints
    test rax, rax
    jz 9f
    cmp dword ptr [rax+16], 2
    jb 9f
    mov ecx, [rax+32]
    mov edx, 1
    test ecx, 1
    jz 1f
    cmp dword ptr [rax+36], 0
    jne 1f
    xor edx, edx                    # it says that it does not
1:  mov [rbx+W_INPUT], edx
    xor edx, edx
    test ecx, 64
    jz 2f
    cmp dword ptr [rax+16], 9
    jb 2f
    mov edx, [rax+64]
2:  mov [rbx+W_GROUP], edx
9:  ret

# rbx: window, `types`: what it says it is → eax: TOPLEVEL, POPUP or SPLASH
fn kind_guess
    cmp dword ptr [rbx+W_FREE], 0
    jne 8f
    # nothing can be done with it at all: it can only be a menu of some kind
    cmp qword ptr [no_functions], 0
    jne 8f
    mov esi, [rbx+W_CLASS_LEN]
    test esi, esi
    jle 1f
    lea rdi, [rbx+W_CLASS]
    if_is rdi, rsi, "yabridge-host.exe", 8f
    mov esi, [rbx+W_CLASS_LEN]
    lea rdi, [rbx+W_CLASS]
    if_is rdi, rsi, "yabridge-host.exe.so", 8f
1:  # one size, and no title bar
    xor r12d, r12d
    cmp dword ptr [rbx+W_HINTS], 3
    jne 2f
    mov rax, [rbx+W_MINW]
    cmp rax, [rbx+W_MAXW]
    jne 2f
    cmp dword ptr [rbx+W_DECOR], 1
    jne 2f
    inc r12d
2:  cmp qword ptr [type_count], 0
    jne 3f
    cmp dword ptr [rbx+W_PARENT], 0
    je 7f
    jmp 5f
3:  xor ecx, ecx
4:  cmp ecx, [type_count]
    jae 7f
    mov eax, [types+rcx*4]
    inc ecx
    cmp eax, [atoms+A_NET_WM_WINDOW_TYPE_NORMAL]
    je 7f
    cmp eax, [atoms+A_NET_WM_WINDOW_TYPE_DIALOG]
    je 5f
    cmp eax, [atoms+A_NET_WM_WINDOW_TYPE_UTILITY]
    je 6f
    cmp eax, [atoms+A_NET_WM_WINDOW_TYPE_SPLASH]
    je 71f
    .irp each, MENU, POPUP_MENU, DROPDOWN_MENU, TOOLTIP, DND, COMBO
    cmp eax, [atoms+A_NET_WM_WINDOW_TYPE_\each]
    je 8f
    .endr
    jmp 4b
5:  cmp dword ptr [rbx+W_PARENT], 0
    je 7f
6:  test r12d, r12d
    jnz 8f
7:  mov eax, TOPLEVEL
    done
71: mov eax, SPLASH
    done
8:  mov eax, POPUP
    mov dword ptr [rbx+W_PARENT], 0
    done

.section .rodata
token_name: .ascii "XDG_ACTIVATION_TOKEN="
.set TOKEN_NAME, .-token_name
# edi: process of the window rbx: whoever started it from a menu gave it a permission to come up in front, for its first window
fn token_read
    mov r12d, edi
    xor ecx, ecx
1:  cmp ecx, [pid_count]
    jae 2f
    cmp [pids+rcx*4], r12d
    je 9f
    inc ecx
    jmp 1b
2:  cmp ecx, PIDS
    jae 9f
    mov [pids+rcx*4], r12d
    inc qword ptr [pid_count]
    call sb_begin
    say_ "/proc/"
    mov edi, r12d
    call sb_num
    say_ "/environ"
    call sb_end
    inv read_file, rax, rdx
    test rax, rax
    jz 9f
    mov r12, rax
    lea r13, [rax+rdx]
3:  # a variable each, with a zero behind it
    lea rax, [r12+TOKEN_NAME]
    cmp rax, r13
    ja 9f
    inv str_eq, r12, TOKEN_NAME, "offset token_name", TOKEN_NAME
    jyes 5f
4:  cmp r12, r13
    jae 9f
    inc r12
    cmp byte ptr [r12-1], 0
    jne 4b
    jmp 3b
5:  add r12, TOKEN_NAME
    xor ecx, ecx
6:  lea rax, [r12+rcx]
    cmp rax, r13
    jae 7f
    cmp byte ptr [rax], 0
    je 7f
    inc ecx
    jmp 6b
7:  cmp ecx, 1000
    ja 9f
    inv dup, r12, rcx
    mov [rbx+W_TOKEN], rax
    mov [rbx+W_TOKEN+8], rdx
9:  done

# ---- what happens ----
fn x_events
1:  call x_queued
    jz 9f
2:  mov rax, [ev_first]
    cmp rax, [ev_last]
    je 1b
    inc qword ptr [ev_first]
    and eax, EV_MASK
    shl eax, 5
    movaps xmm0, [events+rax]
    movaps xmm1, [events+rax+16]
    movaps [now], xmm0
    movaps [now+16], xmm1
    mov ebx, offset now
    call x_event
    cmp qword ptr [quit], 0
    je 2b
9:  done

# rbx: an event
fn x_event
    movzx r12d, byte ptr [rbx]
    and r12d, 0x7f
    call clip_event
    jyes 9f
    mov eax, r12d
    sub eax, [ev_randr]
    cmp eax, 1
    jne 1f
    cmp byte ptr [rbx+1], 5         # screens have come or gone
    jne 9f
    mov qword ptr [names_old], 1
9:  done
1:  lea eax, [r12-16]
    cmp eax, 33-16
    ja 9b
    jmp qword ptr [x_does+rax*8]
.section .rodata
.balign 8
x_does: .quad x_created, x_destroyed, x_unmapped, x_mapped, x_wants_map, x_reparented, x_configured, x_wants_place, x_none, x_none, x_none
    .quad x_none, x_property, x_none, x_none, x_none, x_none, x_message
.section .text.x_event
x_none:
    done
x_created:
    lea rsi, [rbx+12]
    movzx edx, byte ptr [rbx+22]
    mov edi, [rbx+8]
    call window_new
    done
x_destroyed:
    mov edi, [rbx+8]
    call window_of
    test rax, rax
    jz x_none
    inv window_gone, rax
    done
x_reparented:
    mov eax, [rbx+12]
    cmp eax, [x_root]
    jne x_destroyed
    # it stands on its own now
    xr 14, 0, [rbx+8]
    mov r13d, eax
    xr 3, 0, [rbx+8]
    mov r14d, eax
    mov edi, r13d
    call x_reply
    jz x_none
    mov rax, [rax+12]
    mov [rbx+16], rax
    mov edi, r14d
    call x_reply
    jz x_none
    movzx edx, byte ptr [rax+27]
    lea rsi, [rbx+16]
    mov edi, [rbx+8]
    call window_new
    done
x_wants_map:
    xr 12, 0, [rbx+8], 0x40, 1      # below the others until the desktop shows it
    xr 8, 0, [rbx+8]
    done
x_mapped:
    mov edi, [rbx+8]
    call window_of
    test rax, rax
    jz x_none
    mov rbx, rax
    xr 2, 0, [rbx+W_ID], 0x800, 0x400000 # changes of its properties are to be told
    call window_read
    jno x_none
    inv wm_state, [rbx+W_ID], 1
    mov dword ptr [rbx+W_MAPPED], 1
    inv role_try, rbx
    done
x_unmapped:
    mov edi, [rbx+8]
    call window_of
    test rax, rax
    jz x_none
    mov rbx, rax
    inv window_hidden, rbx
    mov eax, [rbx+W_ID]
    cmp [active], eax
    jne 1f
    inv focus_set, [last_focused]
1:  xr 2, 0, [rbx+W_ID], 0x800, 0
    inv wm_state, [rbx+W_ID], 0
    done
x_configured:
    mov edi, [rbx+8]
    call window_of
    test rax, rax
    jz x_none
    lea rsi, [rbx+16]
    mov rbx, rax
    mov edi, offset place
    call sizes_read
    movdqu xmm0, [place]
    movups xmm1, [rbx+W_X]
    pcmpeqd xmm1, xmm0
    pmovmskb eax, xmm1
    cmp eax, 0xffff
    je x_none
    mov r12, [rbx+W_SURF]
    cmp dword ptr [rbx+W_KIND], POPUP
    je 1f
    cmp dword ptr [rbx+W_MAPPED], 0
    jne 2f
1:  movups [rbx+W_X], xmm0
2:  cmp dword ptr [rbx+W_MAPPED], 0
    je x_none
    test r12, r12
    jz x_none
    mov eax, [r12+S_ROLE]
    cmp eax, TOPLEVEL
    jb x_none
    je 3f
    cmp dword ptr [base_version], 3
    jb x_none
    call popup_place
    req [r12+S_TOP], 2, [r12+S_POS], 0
    done
3:  mov rax, [place+8]
    cmp rax, [rbx+W_W]
    mov [rbx+W_W], rax
    inv surface_fit, r12
    done
.section .bss
.balign 16
place: .skip 16
.section .text.x_event
# It would like to be somewhere else, or of another size
x_wants_place:
    mov edi, [rbx+8]
    call window_of
    mov r12, rax
    movzx r13d, word ptr [rbx+26]   # which of these it says: x, y, width, height
    and r13d, 15
    test r12, r12
    jz 2f
    cmp dword ptr [r12+W_MAPPED], 0
    je 2f
    cmp dword ptr [r12+W_KIND], POPUP
    je 2f
    # Windows cannot place themselves on the desktop
    test r13d, 3
    jz 1f
    call follows
1:  and r13d, 12
2:  xr_begin 12
    mov edi, [rbx+8]
    call x_num
    mov edi, r13d
    call x_num
    xor r14d, r14d
3:  bt r13d, r14d
    jnc 4f
    movsx edi, word ptr [rbx+16+r14*2]
    cmp r14d, 2
    jb 31f
    movzx edi, di
31: call x_num
4:  inc r14d
    cmp r14d, 4
    jb 3b
    xr_end
    done
# r12: a window that wants to move, rbx: the event. A window without a title bar often lets itself be dragged by following the pointer: the
# desktop is asked to drag it instead.
leaf follows
    movzx eax, word ptr [rbx+20]
    cmp eax, [r12+W_W]
    jne 9f
    movzx eax, word ptr [rbx+22]
    cmp eax, [r12+W_H]
    jne 9f
    movsx eax, word ptr [rbx+16]
    cmp eax, [r12+W_X]
    jne 1f
    movsx eax, word ptr [rbx+18]
    cmp eax, [r12+W_Y]
    je 9f
1:  cmp dword ptr [r12+W_HELD], 0
    je 9f
    # (once may be a window that centres itself after a click)
    inc dword ptr [r12+W_MOVES]
    cmp dword ptr [r12+W_MOVES], 2
    jb 9f
    mov dword ptr [r12+W_HELD], 0
    mov rdi, r12
    jmp window_drag
9:  ret
# rdi: a window: the desktop drags it from now on
fn window_drag
    mov rbx, rdi
    cmp dword ptr [rbx+W_CLICKED], 0
    je 9f
    call toplevel_of
    jno 9f
    req [r13+S_TOP], 5, [x_seat], [rbx+W_CLICK]
9:  done

.section .text.x_event
x_property:
    cmp byte ptr [rbx+16], 0        # (it is gone)
    jne x_none
    mov edi, [rbx+4]
    call window_of
    test rax, rax
    jz x_none
    mov r14d, [rbx+8]
    mov rbx, rax
    mov r12, [rbx+W_SURF]
    cmp r14d, X_WM_NAME
    je 1f
    cmp r14d, [atoms+A_NET_WM_NAME]
    je 2f
    cmp r14d, X_WM_CLASS
    je 3f
    cmp r14d, X_WM_HINTS
    je 4f
    cmp r14d, X_WM_NORMAL_HINTS
    je 5f
    cmp r14d, [atoms+A_MOTIF_WM_HINTS]
    je 6f
    cmp r14d, [atoms+AWM_PROTOCOLS]
    jne x_none
    mov edx, X_ATOM
    call 8f
    call got_protocols
    done
1:  cmp dword ptr [rbx+W_NAMED], 2
    je x_none
    xor edx, edx
    call 8f
    mov esi, 1
    jmp 21f
2:  mov edx, [atoms+AUTF8_STRING]
    call 8f
    mov esi, 2
21: call got_name
    inv title_tell, rbx
    test r12, r12
    jz x_none
    mov rdi, [r12+S_BAR]
    test rdi, rdi
    jz x_none
    call bar_again
    done
3:  mov edx, X_STRING
    call 8f
    call got_class
    inv class_tell, rbx
    done
4:  mov edx, X_WM_HINTS
    call 8f
    call got_hints
    done
5:  mov edx, X_WM_SIZE_HINTS
    call 8f
    call got_sizes
    inv toplevel_of, rbx
    jno x_none
    inv sizes_tell, r12
    done
6:  mov r13d, [rbx+W_DECOR]
    mov edx, r14d
    call 8f
    call got_motif
    cmp [rbx+W_DECOR], r13d
    je x_none
    # it draws its title bar itself from now on, or no longer does
    inv toplevel_of, rbx
    jno x_none
    cmp dword ptr [rbx+W_DECOR], 1
    jne 7f
    inv bar_free, r12
    inv surface_fit, r12
    done
7:  inv bar_new, r12
    inv surface_fit, r12
    done
8:  # edx: type → rax: the answer
    inv x_ask_prop, [rbx+W_ID], r14, , 256
    mov edi, eax
    jmp x_reply

# Its program asks for something
x_message:
    mov edi, [rbx+4]
    call window_of
    test rax, rax
    jz x_none
    mov r12, rax
    mov r14d, [rbx+8]
    mov r15d, [rbx+12]
    cmp r14d, [atoms+AWL_SURFACE_SERIAL]
    je 1f
    cmp r14d, [atoms+A_NET_WM_STATE]
    je 2f
    cmp r14d, [atoms+A_NET_ACTIVE_WINDOW]
    je 3f
    cmp r14d, [atoms+AWM_CHANGE_STATE]
    je 4f
    cmp r14d, [atoms+A_NET_WM_MOVERESIZE]
    je 5f
    done
1:  # which surface it is on
    mov rax, [rbx+12]
    mov [r12+W_LO], rax
    mov dword ptr [r12+W_LINKED], 1
    inv window_find, r12
    done
2:  # to be as large as the screen, or not: 0 no, 1 yes, 2 the other way
    inv toplevel_of, r12
    jno x_none
    cmp r15d, 2
    ja x_none
    mov eax, [rbx+16]
    mov ecx, [rbx+20]
    .irp each, A_NET_WM_STATE_MAXIMIZED_VERT, A_NET_WM_STATE_MAXIMIZED_HORZ
    cmp eax, [atoms+\each]
    je 21f
    cmp ecx, [atoms+\each]
    je 21f
    .endr
    jmp 23f
21: mov edx, MAXIMIZED
    call 29f
    jno 22f
    req [r13+S_TOP], 9
    jmp 23f
22: req [r13+S_TOP], 10
23: mov eax, [rbx+16]
    mov ecx, [rbx+20]
    cmp eax, [atoms+A_NET_WM_STATE_FULLSCREEN]
    je 24f
    cmp ecx, [atoms+A_NET_WM_STATE_FULLSCREEN]
    jne x_none
24: mov edx, FULLSCREEN
    call 29f
    jno 25f
    req [r13+S_TOP], 11, 0
    done
25: req [r13+S_TOP], 12
    done
29: mov eax, r15d
    cmp eax, 2
    jne 291f
    xor eax, eax
    test [r13+S_STATE], edx
    setz al
291: test eax, eax
    ret
3:  inv window_activate, r12
    done
4:  # put away
    cmp r15d, 3
    jne x_none
    inv toplevel_of, r12
    jno x_none
    req [r13+S_TOP], 13
    done
5:  # dragged, or resized by an edge: where the pointer is, which edge, which button
    cmp dword ptr [rbx+24], 1
    jne x_none
    mov r15d, [rbx+20]
    cmp r15d, 8
    ja x_none
    jb 51f
    inv window_drag, r12
    done
51: cmp dword ptr [r12+W_CLICKED], 0
    je x_none
    inv toplevel_of, r12
    jno x_none
    movzx eax, byte ptr [edge_numbers+r15]
    req [r13+S_TOP], 6, [x_seat], [r12+W_CLICK], eax
    done
.section .rodata
edge_numbers: .byte 5, 1, 9, 8, 10, 2, 6, 4

# What waits until everything that has come is dealt with
fn layer_later
    # a title with letters that need another font
    cmp qword ptr [fonts_wanted], 0
    je 2f
    call fonts_more
    jz 2f
    mov rbx, [surfs]
3:  test rbx, rbx
    jz 2f
    mov rdi, [rbx+S_BAR]
    test rdi, rdi
    jz 4f
    call bar_again
4:  mov rbx, [rbx+S_NEXT]
    jmp 3b
2:
    cmp qword ptr [names_old], 0
    je 1f
    call screens_name
1:  call focus_later
    done
