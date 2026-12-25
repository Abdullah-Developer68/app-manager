# The pointer: what is under it, clicks, the wheel, the words that explain a button, and its picture.
.include "macros.inc"
.include "ui.inc"
.include "wl.inc"

.set DOUBLE_CLICK, 400              # milliseconds
.set TIP_AFTER, 500
.set NOTCH, 57*U                    # how far one notch of a wheel goes: three lines

.section .bss
.balign 8
.globl pointer_in, input_serial, enter_serial, pointer, tip_at, units_x, units_y
pointer: .skip 8
keyboard: .skip 8
pointer_in: .skip 8                 # it is over the window
units_x: .skip 4                    # where, in units
units_y: .skip 4
input_serial: .skip 8               # the last click or key: some requests need one
enter_serial: .skip 8
click_time: .skip 4                 # the last click
click_button: .skip 4
click_x: .skip 4
click_y: .skip 4
clicks: .skip 8                     # how many in a row
dragging: .skip 8                   # text is being selected
hot_box: .skip 8                    # the rows of pixels that show what is under the pointer: from, to
wheel: .skip 8                      # in 120ths of a notch, since the last `frame`
smooth: .skip 8                     # the same from a touchpad: 256ths of a pixel
source: .skip 8
.balign 8
tip_at: .skip 8                     # when the words are shown, 0: not now
tip_next: .skip 16                  # which
tip_room: .skip 512
tip_zone: .skip 16                  # what they are about

leaf seat_says
    test esi, esi
    jz 1f
    ret
1:  jmp seat_has
fn seat_has
    mov ebx, [rdx]
    # a pointer
    test ebx, 1
    jz 2f
    cmp dword ptr [pointer], 0
    jne 3f
    inv wl_new, "offset pointer_says", 0
    mov [pointer], eax
    req [w_seat], 0, eax
    call cursor_begin
    jmp 3f
2:  cmp dword ptr [pointer], 0
    je 3f
    mov qword ptr [pointer_in], 0
    call cursor_end
    cmp qword ptr [seat_version], 3
    jb 21f
    req [pointer], 1
21: mov dword ptr [pointer], 0
3:  # a keyboard
    test ebx, 2
    jz 4f
    cmp dword ptr [keyboard], 0
    jne 9f
    inv wl_new, "offset keyboard_says", 0
    mov [keyboard], eax
    req [w_seat], 1, eax
    jmp 9f
4:  cmp dword ptr [keyboard], 0
    je 9f
    call keys_up
    cmp qword ptr [seat_version], 3
    jb 41f
    req [keyboard], 0
41: mov dword ptr [keyboard], 0
9:  done

fn pointer_says
    mov rbx, rdx
    cmp esi, 10
    jae 9f
    jmp qword ptr [pointer_table+rsi*8]
.section .rodata
.balign 8
pointer_table: .quad p_enter, p_leave, p_motion, p_button, p_axis, p_frame, p_source, p_stop, p_discrete, p_120
.section .text.pointer_says
p_enter:
    mov eax, [rbx]
    mov [enter_serial], eax
    mov qword ptr [pointer_in], 1
    mov eax, [rbx+4]
    cmp eax, [surface]
    jne 9f
    call cursor_again
    mov edi, [rbx+8]
    mov esi, [rbx+12]
    call point_is
    call hover
    jmp 9f
p_leave:
    mov qword ptr [pointer_in], 0
    mov qword ptr [down], 0
    mov qword ptr [dragging], 0
    call hover
    jmp 9f
p_motion:
    mov edi, [rbx+4]
    mov esi, [rbx+8]
    call point_is
    call hover
    cmp qword ptr [dragging], 0
    je 9f
    mov edi, [units_x]
    call field_drag
    jmp 9f
p_button:
    mov eax, [rbx]
    mov [input_serial], eax
    mov edi, [rbx+8]
    mov esi, [rbx+4]
    cmp dword ptr [rbx+12], 0
    je 1f
    call pressed
    jmp 9f
1:  call released
    jmp 9f
p_axis:
    cmp dword ptr [rbx+4], 0
    jne 9f
    mov eax, [rbx+8]
    add [smooth], eax
    cmp qword ptr [seat_version], 5
    jae 9f
p_frame:
    call wheel_turns
    jmp 9f
p_source:
    mov eax, [rbx]
    mov [source], rax
    jmp 9f
p_discrete:
    cmp dword ptr [rbx], 0
    jne 9f
    imul eax, dword ptr [rbx+4], 120
    add [wheel], eax
    jmp 9f
p_120:
    cmp dword ptr [rbx], 0
    jne 9f
    mov eax, [rbx+4]
    add [wheel], eax
p_stop:
9:  done

# edi, esi: where it is: 256ths of a pixel of the desktop
leaf point_is
    sar edi, 2
    sar esi, 2
    mov [units_x], edi
    mov [units_y], esi
    # in pixels of the screen
    movsxd rax, edi
    imul rax, [dev_k]
    sar rax, 32
    mov [mouse_x], eax
    movsxd rax, esi
    imul rax, [dev_k]
    sar rax, 32
    mov [mouse_y], eax
    ret

# Looks what is under the pointer
fn hover
    xor ebx, ebx
    xor r12d, r12d                  # its pointer
    cmp qword ptr [pointer_in], 0
    je 2f
    call edge_at
    test eax, eax
    jz 1f
    movzx r12d, byte ptr [edge_cursors+rax]
    jmp 2f
1:  mov edi, [mouse_x]
    mov esi, [mouse_y]
    call zone_at
    mov rbx, rax
    test rbx, rbx
    jz 2f
    mov r12d, [rbx+Z_CURSOR]
2:  cmp qword ptr [pointer_in], 0
    je 3f
    mov edi, r12d
    call cursor_set
3:  xor r13d, r13d                  # what a click there does
    xor r14d, r14d
    test rbx, rbx
    jz 4f
    mov r13, [rbx+Z_DO]
    mov r14, [rbx+Z_ARG]
    cmp r13, offset do_nothing
    jne 4f
    xor r13d, r13d
    xor r14d, r14d
4:  cmp r13, [hot]
    jne 5f
    cmp r14, [hot+8]
    je 6f
5:  mov [hot], r13
    mov [hot+8], r14
    call hot_changed                # it looks different now, and so does what it was before
    mov qword ptr [hot_box], 0
    test r13, r13
    jz 6f
    mov eax, [rbx+Z_Y0]
    mov [hot_box], eax
    mov eax, [rbx+Z_Y1]
    mov [hot_box+4], eax
    call hot_changed
6:  # the words about it
    cmp r13, [tip_zone]
    jne 7f
    cmp r14, [tip_zone+8]
    je 9f
7:  mov [tip_zone], r13
    mov [tip_zone+8], r14
    call tip_away
    test r13, r13
    jz 9f
    mov rcx, [rbx+Z_TIP+8]
    test rcx, rcx
    jz 9f
    cmp rcx, 512
    ja 9f
    mov [tip_next+8], rcx
    mov rsi, [rbx+Z_TIP]
    mov edi, offset tip_room
    mov [tip_next], rdi
    rep movsb
    call ticks
    add rax, TIP_AFTER
    mov [tip_at], rax
9:  done
# After a picture: the places may be others
fn hover_again
    # what was under it may have moved, and is drawn in its new place as if it still were
    cmp qword ptr [hot], 0
    je 3f
    mov qword ptr [hot_box], 0
    mov eax, offset zones
    mov rcx, [zone_count]
    mov rdx, [hot]
    mov rsi, [hot+8]
1:  test rcx, rcx
    jz 3f
    cmp [rax+Z_DO], rdx
    jne 2f
    cmp [rax+Z_ARG], rsi
    jne 2f
    mov edi, [rax+Z_Y0]
    mov [hot_box], edi
    mov edi, [rax+Z_Y1]
    mov [hot_box+4], edi
    jmp 3f
2:  add rax, Z_BYTES
    dec rcx
    jmp 1b
3:  cmp qword ptr [pointer_in], 0
    je 4f
    call hover
4:  done
# The rows in which the pointer shows have to be drawn again: some more than the place itself, since a row lights up with its buttons
leaf hot_changed
    mov eax, 12*U
    call dev
    mov esi, [hot_box]
    mov ecx, [hot_box+4]
    test ecx, ecx
    jz 1f
    sub esi, eax
    add ecx, eax
    xor edi, edi
    mov edx, [fb_w]
    jmp damage
1:  ret

# → eax: the edge of the window that is dragged from here: 1 top, 2 bottom, 4 left, 8 right, or two of them
leaf edge_at
    xor eax, eax
    mov r8d, [win_margin]
    test r8d, r8d
    jz 9f
    call 1f
    test eax, eax
    jz 9f
    # the corners reach further
    mov r8d, 1434
1:  xor eax, eax
    mov ecx, [units_y]
    cmp ecx, r8d
    jge 2f
    or eax, 1
    jmp 3f
2:  mov edx, [win_h]
    sub edx, r8d
    cmp ecx, edx
    jl 3f
    or eax, 2
3:  mov ecx, [units_x]
    cmp ecx, r8d
    jge 4f
    or eax, 4
    ret
4:  mov edx, [win_w]
    sub edx, r8d
    cmp ecx, edx
    jl 9f
    or eax, 8
9:  ret
.section .rodata
edge_cursors: .byte C_ARROW, C_NS, C_NS, C_ARROW, C_EW, C_NWSE, C_NESW, C_ARROW, C_EW, C_NESW, C_NWSE, C_ARROW, 0, 0, 0, 0

# ---- clicks ----
# edi: which button, esi: when
fn pressed
    mov r12d, edi
    # how many in a row
    mov eax, esi
    sub eax, [click_time]
    mov [click_time], esi
    cmp eax, DOUBLE_CLICK
    ja 1f
    cmp [click_button], r12d
    jne 1f
    mov eax, [units_x]
    sub eax, [click_x]
    add eax, 5*U
    cmp eax, 10*U
    ja 1f
    mov eax, [units_y]
    sub eax, [click_y]
    add eax, 5*U
    cmp eax, 10*U
    ja 1f
    inc qword ptr [clicks]
    jmp 2f
1:  mov qword ptr [clicks], 1
2:  mov [click_button], r12d
    mov eax, [units_x]
    mov [click_x], eax
    mov eax, [units_y]
    mov [click_y], eax
    call tip_away
    call edge_at
    test eax, eax
    jz 3f
    cmp r12d, 0x110
    jne 9f
    mov edi, [input_serial]
    mov esi, eax
    call window_resize
    jmp 9f
3:  mov edi, [mouse_x]
    mov esi, [mouse_y]
    call zone_at
    mov rbx, rax
    test rbx, rbx
    jz 9f
    cmp r12d, 0x111                 # the right one
    je 7f
    cmp r12d, 0x110
    jne 9f
    # what had the keyboard has it no longer
    mov qword ptr [focus_seen], 0
    cmp qword ptr [focus], 0
    je 4f
    cmp qword ptr [dialog_open], 0
    jne 4f
    mov qword ptr [focus], 0
    call damage_all
4:  test dword ptr [rbx+Z_FLAGS], Z_BAR
    jnz 6f
    mov rax, [rbx+Z_DO]
    cmp rax, offset do_nothing
    je 9f
    mov [down], rax
    mov rax, [rbx+Z_ARG]
    mov [down+8], rax
    call hot_changed
    test dword ptr [rbx+Z_FLAGS], Z_FIELD
    jz 9f
    mov qword ptr [dragging], 1
    call do_field
    mov edi, [units_x]
    mov esi, [clicks]
    call keys_held
    mov edx, eax
    and edx, 1
    call field_press
    jmp 9f
6:  # the window is moved by its bar
    cmp qword ptr [clicks], 2
    je 61f
    mov edi, [input_serial]
    call window_move
    jmp 9f
61: call do_maximize
    jmp 9f
7:  test dword ptr [rbx+Z_FLAGS], Z_BAR
    jz 9f
    mov edi, [input_serial]
    mov esi, [units_x]
    sar esi, 6
    mov edx, [units_y]
    sar edx, 6
    call window_menu
9:  done
# edi: which button
fn released
    cmp edi, 0x110
    jne 9f
    mov qword ptr [dragging], 0
    mov r12, [down]
    mov r13, [down+8]
    test r12, r12
    jz 9f
    mov qword ptr [down], 0
    call hot_changed
    # a click is one only if the pointer is still there
    call edge_at
    test eax, eax
    jnz 9f
    mov edi, [mouse_x]
    mov esi, [mouse_y]
    call zone_at
    test rax, rax
    jz 9f
    cmp [rax+Z_DO], r12
    jne 9f
    cmp [rax+Z_ARG], r13
    jne 9f
    cmp r12, offset do_field        # (it had its turn when the button went down)
    je 9f
    mov rdi, r13
    call r12
9:  done

# ---- the wheel ----
fn wheel_turns
    mov eax, [wheel]
    test eax, eax
    jz 1f
    imul eax, eax, NOTCH
    cdq
    mov ecx, 120
    idiv ecx
    jmp 2f
1:  cmp qword ptr [source], 0       # (a wheel says both)
    je 3f
    mov eax, [smooth]
    sar eax, 2
2:  mov r12d, eax
3:  mov dword ptr [wheel], 0
    mov dword ptr [smooth], 0
    test eax, eax
    jz 9f
    call keys_held
    test eax, 1
    jnz 9f                          # (sideways)
    # the list the pointer is in
    mov rbx, [zone_count]
4:  dec rbx
    js 9f
    mov eax, ebx
    shl eax, 6
    lea r13d, [zones+rax]
    mov edi, [mouse_x]
    cmp edi, [r13+Z_X0]
    jl 4b
    cmp edi, [r13+Z_X1]
    jge 4b
    mov edi, [mouse_y]
    cmp edi, [r13+Z_Y0]
    jl 4b
    cmp edi, [r13+Z_Y1]
    jge 4b
    test dword ptr [r13+Z_FLAGS], Z_SCROLL
    jnz 5f
    test dword ptr [r13+Z_FLAGS], Z_WALL
    jnz 9f
    jmp 4b
5:  mov rcx, [r13+Z_ARG]
    movsxd rax, r12d
    add rax, [rcx]
    mov edx, 0
    cmovs rax, rdx
    cmp rax, [rcx]
    je 9f
    mov [rcx], rax
    call tip_away
    mov edi, [r13+Z_X0]
    mov esi, [r13+Z_Y0]
    mov edx, [r13+Z_X1]
    mov ecx, [r13+Z_Y1]
    call damage
9:  done

# ---- words that explain ----
leaf tip_away
    mov qword ptr [tip_at], 0
    cmp qword ptr [tip_on], 0
    je 1f
    mov qword ptr [tip_on], 0
    jmp damage_all
1:  ret
# It is time for them
leaf show_tip
    mov qword ptr [tip_at], 0
    mov rax, [tip_next]
    mov [tip_text], rax
    mov rax, [tip_next+8]
    mov [tip_text+8], rax
    mov eax, [units_x]
    mov [tip_x], eax
    mov eax, [units_y]
    mov [tip_y], eax
    mov qword ptr [tip_on], 1
    jmp damage_all
