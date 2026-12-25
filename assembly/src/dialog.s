# The question before anything is deleted, with everything that would go along listed in it.
.include "macros.inc"
.include "ui.inc"
.set INNER, 438*U                   # 480 without the space around it

.section .bss
.balign 8
.globl dlg_app, dlg_plan, dlg_state, dlg_error, dlg_data, dlg_ticks, dlg_scroll
dlg_app: .skip 8
dlg_state: .skip 8                  # what apt and the home folder have to say: 0 that is being worked out, 1 there is a plan, 2 it cannot be deleted
dlg_plan: .skip 8
dlg_error: .skip 16                 # why not
dlg_data: .skip 8                   # its data goes too
dlg_ticks: .skip 8                  # a byte for each find
dlg_scroll: .skip 8
dlg_x: .skip 4
dlg_y: .skip 4
sum_known: .skip 8
sum_ticked: .skip 8

fn draw_dialog, 8
    mov rbx, [dlg_app]
    mov eax, [in_x]
    mov ecx, [in_y]
    mov edx, [in_w]
    mov esi, [in_h]
    at eax, ecx, edx, esi
    mov edi, [pal+P_SCRIM]
    mov esi, [win_corner]
    call box_fill
    mov edi, offset do_dialog_close
    xor esi, esi
    mov edx, Z_WALL
    xor ecx, ecx
    xor r8d, r8d
    call zone
    # how high it is
    mov dword ptr [dry], 1
    xor edi, edi
    call dialog_body
    mov dword ptr [dry], 0
    lea r14d, [rax+152*U]
    mov ecx, [win_h]
    sub ecx, 140*U
    cmp r14d, ecx
    cmovg r14d, ecx
    mov r12d, [in_w]
    sub r12d, 480*U
    sar r12d, 1
    add r12d, [in_x]
    mov r13d, [in_h]
    sub r13d, r14d
    sar r13d, 1
    add r13d, [in_y]
    at r12d, r13d, 480*U, r14d
    mov edi, 0x80000000
    mov esi, 16*U
    mov edx, 60*U
    mov ecx, 24*U
    call box_shadow
    fill P_CARD, 16*U
    mov edi, [pal+P_SHINE]
    movss xmm0, [g_06]
    call faded
    mov edi, eax
    mov esi, 16*U
    call box_shine
    edge P_BORDER, 16*U
    mov edi, offset do_nothing
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    xor r8d, r8d
    call zone
    # what it is about
    add r12d, 21*U
    mov rdi, rbx
    mov esi, r12d
    lea edx, [r13+21*U]
    mov ecx, 44*U
    call app_icon
    call sb_begin
    cmp qword ptr [dlg_state], 2
    je 1f
    say_ "Delete "
1:  inv sb_str, [rbx+APP_NAME], [rbx+APP_NAME+8]
    cmp qword ptr [dlg_state], 2
    je 11f
    mov dil, '?'
    call sb_char
    jmp 12f
11: say_ " can’t be deleted"
12: style 17*U, SEMIBOLD, P_TEXT
    line_height 24*U
    call sb_peek
    mov rdi, rax
    mov rsi, rdx
    lea edx, [r12+58*U]
    lea ecx, [r13+21*U+U/2]
    mov r8d, INNER-58*U
    call put_cut
    line_height 19*U
    call sb_begin
    mov rax, [rbx+APP_SOURCE]
    shl eax, 4
    inv sb_str, [kind_words+rax], [kind_words+rax+8]
    cmp qword ptr [rbx+APP_SIZE], -1
    je 2f
    say_ " · "
    inv sb_size, [rbx+APP_SIZE]
2:  cmp qword ptr [rbx+APP_SOURCE], DEBIAN
    jne 3f
    say_ " · "
    inv app_identifier, rbx
    inv sb_str, rax, rdx
3:  style 12*U, REGULAR, P_TEXT2
    call sb_peek
    mov rdi, rax
    mov rsi, rdx
    lea edx, [r12+58*U]
    lea ecx, [r13+45*U+U/2]
    mov r8d, INNER-58*U
    call put_cut
    # the choices
    mov [dlg_x], r12d
    lea ecx, [r13+81*U]
    lea edx, [r14-152*U]
    at r12d, ecx, INNER, edx
    mov edi, offset dialog_body
    mov esi, offset dlg_scroll
    call scrolled
    # and the buttons
    lea r15d, [r13+r14-55*U]
    cmp qword ptr [dlg_state], 0
    jne 4f
    mov esi, r12d
    lea edx, [r15+10*U]
    mov ecx, 14*U
    mov r8d, [pal+P_TEXT2]
    call spinner
    style 12*U, REGULAR, P_TEXT2
    lea edx, [r12+22*U]
    lea ecx, [r15+7*U+U/2]
    put_lit edx, ecx, "Checking…"
4:  lea r13d, [r12+INNER]
    mov dword ptr [ts_size], 13*U
    cmp qword ptr [dlg_state], 2
    je 6f
    lit r14, rax, "Delete app"
    cmp qword ptr [dlg_data], 0
    je 5f
    lit r14, rax, "Delete app and data"
5:  mov [rbp+v0], rax
    inv button_width, r14, [rbp+v0]
    sub r13d, eax
    mov ecx, eax
    at r13d, r15d, ecx, 34*U
    mov edx, DANGER|OFF
    mov eax, DANGER
    cmp qword ptr [dlg_state], 1
    cmove edx, eax
    mov ecx, offset do_dialog_delete
    xor r8d, r8d
    inv button, r14, [rbp+v0]
    sub r13d, 8*U
6:  mov dword ptr [ts_size], 13*U
    lit r14, rax, "Cancel"
    cmp qword ptr [dlg_state], 2
    jne 7f
    lit r14, rax, "Close"
7:  mov [rbp+v0], rax
    inv button_width, r14, [rbp+v0]
    sub r13d, eax
    mov ecx, eax
    at r13d, r15d, ecx, 34*U
    mov ecx, offset do_dialog_close
    mov r8d, 1
    inv button, r14, [rbp+v0], PLAIN
    done
strs kind_words, "Debian package", "Flatpak", "Snap", "AppImage", "Installed by hand"
.section .rodata
.balign 4
g_06: .float 0.6
g_055: .float 0.55
g_008: .float 0.08

# edi: where it begins → eax: where it ends
fn dialog_body
    mov [dlg_y], edi
    cmp qword ptr [dlg_state], 2
    jne 1f
    mov edx, I_LOCK
    mov ecx, [pal+P_TEXT2]
    inv note, [dlg_error], [dlg_error+8]
    jmp 9f
1:  call choices
    cmp qword ptr [dlg_state], 1
    jne 9f
    cmp qword ptr [dlg_data], 0
    je 2f
    call checklist
2:  call warnings
9:  mov eax, [dlg_y]
    sub eax, 10*U
    done

# How much of what is ticked there is → sum_ticked, and whether all of it was measured → sum_known; eax: how many are ticked
fn add_up
    mov qword ptr [sum_known], 1
    mov qword ptr [sum_ticked], 0
    xor r12d, r12d
    mov rax, [dlg_plan]
    mov rax, [rax+PLAN_DATA]
    mov rsi, [rax+VEC_AT]
    mov rcx, [rax+VEC_LEN]
    mov rdi, [dlg_ticks]
1:  test rcx, rcx
    jz 9f
    cmp byte ptr [rdi], 0
    je 3f
    inc r12d
    mov rax, [rsi+LEFT_SIZE]
    cmp rax, -1
    jne 2f
    mov qword ptr [sum_known], 0
    jmp 3f
2:  add [sum_ticked], rax
3:  inc rdi
    add rsi, LEFT_BYTES
    dec rcx
    jmp 1b
9:  mov eax, r12d
    done

# The two ways to delete
fn choices
    mov rbx, [dlg_app]
    lit r12, r13, "Its settings and data stay, for when you install it again."
    cmp qword ptr [rbx+APP_SOURCE], SNAP
    jne 1f
    lit r12, r13, "Snap saves a copy of its data first, for “snap restore”."
1:  lit rdi, rsi, "App only"
    mov rdx, r12
    mov rcx, r13
    xor r8d, r8d
    call way
    sub dword ptr [dlg_y], 2*U
    lit r12, r13, "Its settings, caches and saved files go to the Trash."
    cmp qword ptr [dlg_state], 1
    jne 8f
    mov rax, [dlg_plan]
    mov rax, [rax+PLAN_DATA]
    cmp qword ptr [rax+VEC_LEN], 0
    jne 3f
    lit r12, r13, "No data of it was found in your home folder."
    cmp qword ptr [rbx+APP_SOURCE], SNAP
    jne 8f
    lit r12, r13, "Snap deletes its data for good, without a copy."
    jmp 8f
3:  call add_up
    mov r14d, eax
    cmp qword ptr [dlg_data], 0
    jne 5f
    lit r12, r13, "You pick which folders go to the Trash."
    cmp qword ptr [sum_known], 0
    je 8f
    cmp qword ptr [sum_ticked], 0
    je 8f
    call sb_begin
    inv sb_size, [sum_ticked]
    say_ " of data was found. You pick what goes to the Trash."
    jmp 7f
5:  lit r12, r13, "Nothing is ticked below, so all of it stays."
    test r14d, r14d
    jz 8f
    lit r12, r13, "What is ticked below goes to the Trash."
    cmp qword ptr [sum_known], 0
    je 8f
    call sb_begin
    say_ "What is ticked below goes to the Trash: "
    inv sb_size, [sum_ticked]
    mov dil, '.'
    call sb_char
7:  call sb_peek
    mov r12, rax
    mov r13, rdx
8:  lit rdi, rsi, "App and its data"
    mov rdx, r12
    mov rcx, r13
    mov r8d, 1
    call way
    done
# One of them. rdi, rsi: title, rdx, rcx: text, r8d: which
fn way, 6
    ststr rbp+v1, rdi, rsi
    ststr rbp+v3, rdx, rcx
    mov r12d, r8d
    style 12*U, REGULAR, P_TEXT2
    line_height 17*U
    mov eax, [dry]
    mov [rbp+v4], eax
    mov dword ptr [dry], 1
    mov r8d, INNER-58*U
    inv put_wrap, [rbp+v3], [rbp+v2], 0, 0
    mov ecx, [rbp+v4]
    mov [dry], ecx
    line_height 19*U
    lea r13d, [rax+45*U]            # height
    mov eax, [dlg_x]
    mov ecx, [dlg_y]
    at eax, ecx, INNER, r13d
    mov edi, offset do_dialog_data
    mov esi, r12d
    mov edx, Z_TAB|C_HAND<<8
    xor ecx, ecx
    xor r8d, r8d
    call zone
    mov r14d, eax
    test eax, FOCUSED
    jz 1f
    mov esi, PANEL_RADIUS
    call box_ring
1:  xor r15d, r15d
    cmp r12, [dlg_data]
    sete r15b
    mov edi, [pal+P_RAISED]
    movss xmm0, [g_06]
    test r15d, r15d
    jz 2f
    mov edi, [pal+P_ACCENT]
    movss xmm0, [g_008]
2:  call faded
    mov edi, eax
    mov esi, PANEL_RADIUS
    call box_fill
    mov eax, [pal+P_BORDER]
    test r14d, HOT
    cmovnz eax, [pal+P_TEXT3]
    test r15d, r15d
    jz 3f
    mov edi, [pal+P_ACCENT]
    movss xmm0, [g_055]
    call faded
3:  mov edi, eax
    mov esi, PANEL_RADIUS
    call box_edge
    mov edi, [dlg_x]
    add edi, 15*U
    mov esi, [dlg_y]
    add esi, 15*U
    mov edx, r15d
    call radio
    style 13*U, MEDIUM, P_TEXT
    mov edx, [dlg_x]
    add edx, 43*U
    mov ecx, [dlg_y]
    add ecx, 13*U
    inv put, [rbp+v1], [rbp+v0]
    style 12*U, REGULAR, P_TEXT2
    line_height 17*U
    mov edx, [dlg_x]
    add edx, 43*U
    mov ecx, [dlg_y]
    add ecx, 32*U
    mov r8d, INNER-58*U
    inv put_wrap, [rbp+v3], [rbp+v2]
    line_height 19*U
    lea eax, [r13+10*U]
    add [dlg_y], eax
    done

# What it left, to choose from
fn checklist, 4
    mov rax, [dlg_plan]
    mov rax, [rax+PLAN_DATA]
    mov r12, [rax+VEC_AT]
    mov r13, [rax+VEC_LEN]
    test r13, r13
    jz 9f
    # how high all are together
    mov eax, 10*U
    xor ecx, ecx
1:  imul edx, ecx, LEFT_BYTES
    add eax, 33*U
    cmp qword ptr [r12+rdx+LEFT_NOTE+8], 0
    je 2f
    add eax, 19*U
2:  inc ecx
    cmp ecx, r13d
    jb 1b
    mov esi, eax
    mov ecx, [dlg_x]
    mov edx, [dlg_y]
    at ecx, edx, INNER, esi
    edge P_BORDER, PANEL_RADIUS
    add dword ptr [dlg_y], 5*U
    xor ebx, ebx
3:  # one of them
    mov r14d, 33*U
    cmp qword ptr [r12+LEFT_NOTE+8], 0
    je 4f
    add r14d, 19*U
4:  mov ecx, [dlg_x]
    add ecx, 5*U
    mov edx, [dlg_y]
    at ecx, edx, INNER-10*U, r14d
    mov edi, offset do_tick
    mov esi, ebx
    mov edx, Z_TAB|C_HAND<<8
    xor ecx, ecx
    xor r8d, r8d
    call zone
    mov r15d, eax
    test r15d, FOCUSED
    jz 5f
    mov esi, RADIUS
    call box_ring
5:  test r15d, HOT
    jz 6f
    fill P_HOVER, RADIUS
6:  mov rax, [dlg_ticks]
    movzx r15d, byte ptr [rax+rbx]
    mov edi, [dlg_x]
    add edi, 15*U
    lea esi, [r14-16*U]
    sar esi, 1
    add esi, [dlg_y]
    mov edx, r15d
    call checkbox
    # its size
    call sb_begin
    cmp qword ptr [r12+LEFT_SIZE], -1
    jne 61f
    say_ "…"
    jmp 62f
61: inv sb_size, [r12+LEFT_SIZE]
62: style 12*U, REGULAR, P_TEXT2
    call sb_peek
    mov rdi, rax
    mov rsi, rdx
    mov edx, [dlg_x]
    add edx, INNER-15*U
    lea ecx, [r14-19*U]
    sar ecx, 1
    add ecx, [dlg_y]
    call put_right
    mov ecx, INNER-66*U
    sub ecx, eax
    mov [rbp+v0], ecx               # room for the path
    call sb_begin
    inv sb_tilde, [r12+LEFT_PATH], [r12+LEFT_PATH+8]
    style 12*U, REGULAR, P_TEXT
    call sb_peek
    mov rdi, rax
    mov rsi, rdx
    mov edx, [dlg_x]
    add edx, 41*U
    mov ecx, [dlg_y]
    add ecx, 7*U
    mov r8d, [rbp+v0]
    call put_cut
    cmp qword ptr [r12+LEFT_NOTE+8], 0
    je 7f
    style 11*U, REGULAR, P_TEXT3
    test r15d, r15d
    jz 63f
    mov eax, [pal+P_WARN]
    mov [ts_color], eax
63: mov edx, [dlg_x]
    add edx, 41*U
    mov ecx, [dlg_y]
    add ecx, 26*U
    mov r8d, [rbp+v0]
    inv put_cut, [r12+LEFT_NOTE], [r12+LEFT_NOTE+8]
7:  add [dlg_y], r14d
    add r12, LEFT_BYTES
    inc ebx
    cmp ebx, r13d
    jb 3b
    add dword ptr [dlg_y], 15*U
9:  done

# What else there is to know before. A line of them: rdi, rsi: text, edx: icon, ecx: its colour
fn note, 2
    mov r12, rdi
    mov r13, rsi
    mov r14d, edx
    mov [rbp+v0], ecx
    style 12*U, REGULAR, P_TEXT2
    line_height 18*U
    mov r15d, [dry]
    mov dword ptr [dry], 1
    mov r8d, INNER-52*U
    inv put_wrap, r12, r13, 0, 0
    mov [dry], r15d
    lea ebx, [rax+20*U]
    mov ecx, [dlg_x]
    mov edx, [dlg_y]
    at ecx, edx, INNER, ebx
    mov edi, [pal+P_RAISED]
    movss xmm0, [g_06]
    call faded
    mov edi, eax
    mov esi, PANEL_RADIUS
    call box_fill
    mov edi, r14d
    mov esi, [dlg_x]
    add esi, 14*U
    mov edx, [dlg_y]
    add edx, 12*U
    mov ecx, 14*U
    mov r8d, [rbp+v0]
    call icon
    mov edx, [dlg_x]
    add edx, 38*U
    mov ecx, [dlg_y]
    add ecx, 10*U
    mov r8d, INNER-52*U
    inv put_wrap, r12, r13
    line_height 19*U
    add ebx, 10*U
    add [dlg_y], ebx
    done
# The text begun is one. edx: icon, ecx: its colour
leaf note_begun
    push rdx
    push rcx
    sub rsp, 8
    call sb_peek
    add rsp, 8
    mov rdi, rax
    mov rsi, rdx
    pop rcx
    pop rdx
    jmp note
# rdi: list of strings: adds them with commas between
fn sb_commas
    mov rbx, [rdi+VEC_AT]
    mov r12, [rdi+VEC_LEN]
    test r12, r12
    jz 9f
1:  inv sb_str, [rbx], [rbx+8]
    add rbx, 16
    dec r12
    jz 9f
    say_ ", "
    jmp 1b
9:  done

fn warnings, 4
    mov rbx, [dlg_app]
    mov r12, [dlg_plan]
    cmp qword ptr [r12+PLAN_RUNNING], 0
    je 1f
    call sb_begin
    inv sb_str, [rbx+APP_NAME], [rbx+APP_NAME+8]
    say_ " is open. Close it first"
    cmp qword ptr [dlg_data], 0
    je 11f
    say_ ", or it may save its data again"
11: mov dil, '.'
    call sb_char
    mov edx, I_ALERT
    mov ecx, [pal+P_WARN]
    call note_begun
1:  mov r13, [r12+PLAN_ALSO]
    cmp qword ptr [r13+VEC_LEN], 0
    je 2f
    call sb_begin
    cmp qword ptr [r13+VEC_LEN], 1
    jne 12f
    say_ "1 package that needs it goes too: "
    jmp 13f
12: inv sb_num, [r13+VEC_LEN]
    say_ " packages that need it go too: "
13: inv sb_commas, r13
    mov dil, '.'
    call sb_char
    mov edx, I_PACKAGE
    mov ecx, [pal+P_WARN]
    call note_begun
2:  mov r13, [r12+PLAN_INSTALL]
    cmp qword ptr [r13+VEC_LEN], 0
    je 3f
    call sb_begin
    say_ "Something else has to take its place, so this gets installed: "
    inv sb_commas, r13
    mov dil, '.'
    call sb_char
    mov edx, I_INFO
    mov ecx, [pal+P_TEXT2]
    call note_begun
3:  cmp qword ptr [rbx+APP_NOTE+8], 0
    je 4f
    mov edx, I_INFO
    mov ecx, [pal+P_TEXT2]
    inv note, [rbx+APP_NOTE], [rbx+APP_NOTE+8]
4:  # the files of something installed by hand
    cmp qword ptr [rbx+APP_SOURCE], SNAP
    jbe 6f
    mov r13, [r12+PLAN_FILES]
    mov r14, [r13+VEC_LEN]
    mov r13, [r13+VEC_AT]
    test r14, r14
    jz 6f
    mov qword ptr [rbp+v0], 0       # icons
    call sb_begin
    say_ "Goes to the Trash: "
    xor r15d, r15d                  # others
41: lit rdx, rcx, "/icons/"
    inv str_find, [r13], [r13+8]
    cmp rax, [data+8]
    jne 42f
    inv str_starts, [r13], [r13+8], [data], [data+8]
    jno 42f
    inc qword ptr [rbp+v0]
    jmp 44f
42: test r15d, r15d
    jz 43f
    say_ ", "
43: inc r15d
    inv sb_tilde, [r13], [r13+8]
44: add r13, 16
    dec r14
    jnz 41b
    cmp qword ptr [rbp+v0], 0
    je 47f
    test r15d, r15d
    jz 45f
    say_ ", "
45: cmp qword ptr [rbp+v0], 1
    jne 46f
    say_ "its icon"
    jmp 47f
46: inv sb_num, [rbp+v0]
    say_ " icon files"
47: mov dil, '.'
    call sb_char
    mov edx, I_FOLDER
    mov ecx, [pal+P_TEXT2]
    call note_begun
6:  cmp qword ptr [dlg_data], 0
    je 9f
    cmp qword ptr [r12+PLAN_PURGES], 0
    je 9f
    lit rdi, rsi, "What the package keeps outside your home folder, such as settings in /etc, is deleted for good."
    mov edx, I_INFO
    mov ecx, [pal+P_TEXT2]
    call note
9:  done
