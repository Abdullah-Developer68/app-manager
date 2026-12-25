# What the user does: pointer, keyboard and touch screen. The desktop says where in units, Xwayland is told pixels. What happens on our own
# title bars is not for Xwayland at all, see titlebar.s.
.include "macros.inc"
.include "layer.inc"

.set LEFT, 0x110

.section .bss
.balign 8
.globl key_serial, pt_bar, pointer_id, cur_ours
pointer_id: .skip 8
pt_surf: .skip 8                    # the surface of a window the pointer is on
pt_bar: .skip 8                     # or the title bar or border
pt_scale: .skip 8                   # of the last window it was on
late: .skip 8                       # a menu it has come to, of which Xwayland does not know yet
late_said: .skip 24                 # and what the desktop has said then
key_serial: .skip 8                 # number of the last thing the keyboard did
finger_scale: .skip 8
cur_said: .skip 24                  # the picture of the pointer Xwayland wants: a set_cursor, in units
cur_ours: .skip 8                   # at the moment it is one of ours

.section .text
# edi: number of an object → rax: the surface of a window it is, or 0
leaf surface_of
    xor eax, eax
    cmp edi, OWN_IDS
    jae 9f
    cmp byte ptr [id_kinds+rdi], K_SURFACE
    jne 9f
    shl edi, 4
    mov rcx, [objects+rdi+8]
    test rcx, rcx
    jz 9f
    cmp qword ptr [rcx+S_WIN], 0
    cmovne rax, rcx
9:  ret
# rdi: where a coordinate is, with 8 bits behind the point, esi: scale: from units to pixels
leaf spot_up
    movsxd rax, dword ptr [rdi]
    imul rax, rsi
    mov ecx, 60
    mov rdx, -60
    test rax, rax
    cmovs rcx, rdx
    add rax, rcx
    cqo
    mov ecx, 120
    idiv rcx
    mov [rdi], eax
    ret

# ---- the pointer ----
fn pointer_tells
    mov r12, rdx
    mov [pointer_id], ecx
    cmp esi, 1
    jb 1f
    je 2f
    cmp esi, 3
    jb 3f
    je 4f
    cmp esi, 5                      # (that this was all of it for now)
    je 5f
    # wheels: not on a title bar
    cmp qword ptr [pt_bar], 0
    jne 9f
5:  lea rdi, [r12-8]
    call w_pass
9:  done
1:  # it comes: serial, surface, x, y
    mov qword ptr [late], 0
    mov edi, [r12+4]
    call bar_of
    test rax, rax
    jz 11f
    mov [pt_bar], rax
    mov qword ptr [pt_surf], 0
    inv bar_enter, rax, [r12+4], [r12]
    inv bar_motion, [pt_bar], [r12+8], [r12+12]
    done
11: mov qword ptr [pt_bar], 0
    mov qword ptr [pt_surf], 0
    mov edi, [r12+4]
    call surface_of
    test rax, rax
    jz 9b
    mov rbx, rax
    mov eax, [rbx+S_ROLE]
    test eax, eax
    jz 9b
    # GTK closes a menu again when the pointer is on it too soon: it is told once the pointer moves
    cmp eax, POPUP
    jne 12f
    mov [late], rbx
    movups xmm0, [r12-8]
    movups [late_said], xmm0
    mov rax, [r12+8]
    mov [late_said+16], rax
    done
12: lea rdi, [r12-8]
    call enters
    done
2:  # it goes: serial, surface
    mov qword ptr [late], 0
    mov rdi, [pt_bar]
    test rdi, rdi
    jz 21f
    mov qword ptr [pt_bar], 0
    call bar_leave
    done
21: mov rax, [pt_surf]
    test rax, rax
    jz 22f
    mov rax, [rax+S_WIN]
    test rax, rax
    jz 22f
    mov dword ptr [rax+W_HELD], 0
22: mov qword ptr [pt_surf], 0
    mov edi, [r12+4]
    call surface_of
    test rax, rax
    jnz 5b
    done
3:  # it moves: time, x, y
    call catch_up
    mov rdi, [pt_bar]
    test rdi, rdi
    jz 31f
    inv bar_motion, , [r12+4], [r12+8]
    done
31: cmp qword ptr [pt_surf], 0
    je 9b
    lea rdi, [r12+4]
    mov esi, [pt_scale]
    call spot_up
    lea rdi, [r12+8]
    mov esi, [pt_scale]
    call spot_up
    jmp 5b
4:  # a button: serial, time, which, whether it is down
    call catch_up
    mov rdi, [pt_bar]
    test rdi, rdi
    jz 41f
    mov esi, [r12]
    mov edx, [r12+4]
    mov ecx, [r12+8]
    mov r8d, [r12+12]
    call bar_button
    done
41: mov rax, [pt_surf]
    test rax, rax
    jz 9b
    mov rax, [rax+S_WIN]
    test rax, rax
    jz 5b
    cmp dword ptr [r12+8], LEFT
    jne 5b
    mov ecx, [r12+12]
    mov [rax+W_HELD], ecx
    test ecx, ecx
    jz 5b
    mov dword ptr [rax+W_MOVES], 0
    mov ecx, [r12]
    mov [rax+W_CLICK], ecx
    mov dword ptr [rax+W_CLICKED], 1
    jmp 5b
# Xwayland is told now that the pointer is on a menu
fn catch_up
    mov rbx, [late]
    test rbx, rbx
    jz 9f
    mov qword ptr [late], 0
    mov edi, offset late_said
    call enters
9:  done
# rbx: surface, rdi: the message that the pointer comes to it
fn enters
    mov r12, rdi
    mov eax, [rbx+S_SCALE]
    mov [pt_scale], eax
    mov [pt_surf], rbx
    lea rdi, [r12+16]
    mov esi, eax
    call spot_up
    lea rdi, [r12+20]
    mov esi, [pt_scale]
    call spot_up
    inv w_pass, r12
    # the picture is ours if it comes from a title bar
    cmp qword ptr [cur_ours], 0
    je 1f
    mov qword ptr [cur_ours], 0
    cmp dword ptr [cur_said], 0
    je 1f
    mov eax, [r12+8]
    mov [cur_said+8], eax
    mov edi, offset cur_said
    call wl_pass
1:  mov r13, [rbx+S_WIN]
    test r13, r13
    jz 9f
    xr 12, 0, [r13+W_ID], 0x40, 0   # above all others
    cmp dword ptr [rbx+S_ROLE], POPUP
    je 9f
    mov [last_hovered], r13
9:  done
# set_cursor: serial, surface, x, y
fn ask_cursor
    mov esi, [pt_scale]
    test esi, esi
    jnz 1f
    mov esi, 120
1:  mov r14d, esi
    mov edi, [rbx+12]
    test edi, edi
    jz 2f
    cmp edi, OWN_IDS
    jae 2f
    shl edi, 4
    mov rdi, [objects+rdi+8]
    test rdi, rdi
    jz 2f
    mov r13, rdi
    mov [r13+S_CURSOR], r14d
    call cursor_fit
    inv held_show, r13
2:  lea rdi, [rbx+16]
    call 7f
    lea rdi, [rbx+20]
    call 7f
    movups xmm0, [rbx]
    movups [cur_said], xmm0
    mov rax, [rbx+16]
    mov [cur_said+16], rax
    cmp qword ptr [pt_bar], 0
    jne 9f
    inv wl_pass, rbx
9:  done
7:  # the point that points: pixels to units, rounded
    movsxd rax, dword ptr [rdi]
    imul rax, rax, 240
    add rax, r14
    lea ecx, [r14*2]
    cqo
    idiv rcx
    mov [rdi], eax
    ret
# locked pointers: where it is to be once it is free
fn ask_hint
    mov r14d, [pt_scale]
    test r14d, r14d
    jz 1f
    lea rdi, [rbx+8]
    call 7f
    lea rdi, [rbx+12]
    call 7f
1:  inv wl_pass, rbx
    done
7:  movsxd rax, dword ptr [rdi]
    imul rax, rax, 120
    cqo
    idiv r14
    mov [rdi], eax
    ret

# ---- the keyboard ----
fn keyboard_tells
    mov r12, rdx
    cmp esi, 1
    jb 1f
    je 2f
    cmp esi, 3
    jb 3f
    ja 9f
    mov eax, [r12]
    mov [key_serial], eax
9:  lea rdi, [r12-8]
    call w_pass
8:  done
1:  # what its keys mean
    call to_x_fd
    done
2:  # it is on a window now: serial, surface, …
    mov edi, [r12+4]
    call surface_of
    test rax, rax
    jz 8b
    mov ecx, [r12]
    mov [key_serial], ecx
    mov rax, [rax+S_WIN]
    mov [to_focus], rax
    mov qword ptr [to_focus_popup], 0
    jmp 9b
3:  # and on this one no longer
    mov edi, [r12+4]
    call surface_of
    test rax, rax
    jz 8b
    mov rax, [rax+S_WIN]
    cmp [to_focus], rax
    jne 31f
    mov qword ptr [to_focus], 0
    jmp 9b
31: mov qword ptr [unfocus], 1
    jmp 9b

# ---- fingers ----
fn touch_tells
    mov r12, rdx
    test esi, esi
    jz 1f
    cmp esi, 2
    je 2f
9:  lea rdi, [r12-8]
    call w_pass
8:  done
1:  # serial, time, surface, id, x, y
    mov edi, [r12+8]
    call bar_of
    test rax, rax
    jz 11f
    # a tap on a button counts at once; anywhere else the finger drags
    mov rbx, rax
    inv bar_enter, rbx, [r12+8], 0
    inv bar_motion, rbx, [r12+16], [r12+20]
    mov r8d, 1
    call 7f
    xor r8d, r8d
    call 7f
    inv bar_leave, rbx
    done
11: mov edi, [r12+8]
    call surface_of
    test rax, rax
    jz 8b
    mov esi, [rax+S_SCALE]
    mov [finger_scale], esi
    mov rbx, [rax+S_WIN]
    lea rdi, [r12+16]
    call spot_up
    lea rdi, [r12+20]
    mov esi, [finger_scale]
    call spot_up
    xr 12, 0, [rbx+W_ID], 0x40, 0
    jmp 9b
2:  # time, id, x, y
    mov esi, [finger_scale]
    test esi, esi
    jz 8b
    lea rdi, [r12+8]
    call spot_up
    lea rdi, [r12+12]
    mov esi, [finger_scale]
    call spot_up
    jmp 9b
7:  mov rdi, rbx
    mov esi, [r12]
    mov edx, [r12+4]
    mov ecx, LEFT
    jmp bar_button

# rdi: a surface that is gone
leaf seat_forget
    xor eax, eax
    cmp [pt_surf], rdi
    jne 1f
    mov [pt_surf], rax
1:  cmp [late], rdi
    jne 2f
    mov [late], rax
2:  mov ecx, [rdi+S_ID]
    cmp [cur_said+12], ecx
    jne 3f
    mov [cur_said], eax
3:  ret
