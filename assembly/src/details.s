# The pane on the right: the application that is selected, or how much room all of them take.
.include "macros.inc"
.include "ui.inc"

.section .bss
.balign 8
.globl details_scroll
details_scroll: .skip 8
col_x: .skip 4                      # the column everything stands in
col_w: .skip 4
col_y: .skip 4                      # how far down it is filled
col_gap: .skip 4                    # between two things in it
the_app: .skip 8

# A page that can be longer than there is room, in the box. rdi: draws it: called with where it begins in edi, it answers with where it ends;
# rsi: where its place is kept
fn scrolled, 12
    mov r12, rdi
    mov r13, rsi
    keep_box rbp+v1
    mov dword ptr [dry], 1
    xor edi, edi
    call r12
    mov dword ptr [dry], 0
    sub eax, [rbp+v1+12]            # what does not fit
    mov ecx, 0
    cmovs eax, ecx
    cmp [r13], rax
    jbe 1f
    mov [r13], rax
1:  take_box rbp+v1
    mov edi, offset do_nothing
    mov rsi, r13
    mov edx, Z_SCROLL
    xor ecx, ecx
    xor r8d, r8d
    call zone
    lea rdi, [rbp+v7]
    call view_in
    mov edi, [rbp+v1+4]
    sub edi, [r13]
    call r12
    lea rdi, [rbp+v7]
    call view_out
    take_box rbp+v1
    done

# The pane, in the box
fn details, 4
    keep_box rbp+v1
    mov dword ptr [bx_w], U
    fill P_DIVIDER
    take_box rbp+v1
    mov eax, [bx_x]
    add eax, 19*U
    mov [col_x], eax
    mov dword ptr [col_w], DETAILS-37*U
    mov edi, offset details_page
    mov esi, offset details_scroll
    call scrolled
    done
# edi: where it begins → eax: where it ends
fn details_page
    add edi, 18*U
    mov [col_y], edi
    mov dword ptr [col_gap], 14*U
    inv app_by_key, [sel_key], [sel_key+8]
    mov [the_app], rax
    test rax, rax
    jz 1f
    call one_app
    jmp 9f
1:  cmp qword ptr [filter], F_UPDATES
    jne 2f
    call update_overview
    jmp 9f
2:  call first_look
    jnz 9f
    call overview
9:  mov eax, [col_y]
    add eax, 18*U
    sub eax, [col_gap]
    done

# ---- things in the column ----
# eax: how high the last thing was
leaf below
    add eax, [col_gap]
    add [col_y], eax
    ret
# Text in as many lines as it takes, in the style that is set. rdi, rsi: text, edx: height of a line
leaf column_text
    mov [ts_line], edx
    mov edx, [col_x]
    mov ecx, [col_y]
    mov r8d, [col_w]
    sub rsp, 8
    call put_wrap
    add rsp, 8
    line_height 19*U
    jmp below
# The same with an icon before it. rdi, rsi: text, edx: icon, or -1 for one that turns, ecx: its colour
fn column_note
    mov r12, rdi
    mov r13, rsi
    mov r8d, ecx
    mov edi, edx
    mov esi, [col_x]
    mov edx, [col_y]
    add edx, 2*U
    mov ecx, 14*U
    cmp edi, -1
    je 1f
    call icon
    jmp 2f
1:  mov r8d, [pal+P_TEXT2]
    call spinner
2:  style 12*U, REGULAR, P_TEXT2
    line_height 18*U
    mov edx, [col_x]
    add edx, 22*U
    mov ecx, [col_y]
    mov r8d, [col_w]
    sub r8d, 22*U
    inv put_wrap, r12, r13
    line_height 19*U
    call below
    done
# A line across the column at eax
leaf column_line
    mov ecx, [col_x]
    mov edx, [col_w]
    mov esi, eax
    at ecx, esi, edx, U
    mov edi, [pal+P_DIVIDER]
    xor esi, esi
    jmp box_fill
# The end of a section, with a line below it
leaf section_end
    mov eax, [col_y]
    sub eax, [col_gap]
    mov dword ptr [col_gap], 14*U
    add eax, 14*U
    mov [col_y], eax
    sub rsp, 8
    call column_line
    add rsp, 8
    mov eax, U
    jmp below
# The title of one. rdi, rsi: words
leaf section
    mov dword ptr [col_gap], 8*U
    push rdi
    style 12*U, REGULAR, P_TEXT3
    pop rdi
    mov edx, 19*U
    jmp column_text
# A button as wide as the column. rdi, rsi: words, edx: kind, rcx, r8: what it does
leaf column_button
    push rcx
    push rdx
    mov ecx, [col_x]
    mov edx, [col_y]
    mov r9d, [col_w]
    at ecx, edx, r9d, 34*U
    mov dword ptr [ts_size], 13*U
    pop rdx
    pop rcx
    sub rsp, 8
    call button
    add rsp, 8
    mov eax, 34*U
    jmp below

# ---- one application ----
# Where it is → rax, rdx: a path, or 0
leaf app_place
    mov rcx, [the_app]
    mov rax, [rcx+APP_SOURCE]
    cmp eax, APPIMAGE
    je 1f
    cmp eax, MANUAL
    je 2f
    lea rsi, [rcx+APP_PROGRAMS]
    jmp 8f
1:  mov rax, [rcx+APP_IDENT]
    mov rdx, [rcx+APP_IDENT+8]
    ret
2:  lea rsi, [rcx+APP_FILES]
    cmp qword ptr [rsi+VEC_LEN], 0
    jne 8f
    lea rsi, [rcx+APP_LAUNCHERS]
8:  xor eax, eax
    xor edx, edx
    cmp qword ptr [rsi+VEC_LEN], 0
    je 9f
    mov rsi, [rsi+VEC_AT]
    mov rax, [rsi]
    mov rdx, [rsi+8]
9:  ret

fn one_app, 4
    mov rbx, [the_app]
    mov rdi, rbx
    mov esi, [col_x]
    mov edx, [col_y]
    mov ecx, 56*U
    call app_icon
    mov eax, 56*U
    call below
    mov dword ptr [col_gap], 4*U
    style 15*U, SEMIBOLD, P_TEXT
    mov edx, 21*U
    inv column_text, [rbx+APP_NAME], [rbx+APP_NAME+8]
    cmp qword ptr [rbx+APP_SUMMARY+8], 0
    je 1f
    style 12*U, REGULAR, P_TEXT2
    mov edx, 18*U
    inv column_text, [rbx+APP_SUMMARY], [rbx+APP_SUMMARY+8]
1:  add dword ptr [col_y], 10*U
    # what is known about it, between two lines
    mov eax, [col_y]
    call column_line
    add dword ptr [col_y], 13*U
    mov dword ptr [col_gap], 6*U
    mov rax, [rbx+APP_SOURCE]
    add eax, F_FROM
    shl eax, 4
    mov rdx, [filter_titles+rax]
    mov rcx, [filter_titles+rax+8]
    lit rdi, rsi, "From"
    call fact
    mov rax, [rbx+APP_SOURCE]
    cmp eax, SNAP
    ja 3f
    shl eax, 4
    mov r12, [ident_words+rax]
    mov r13, [ident_words+rax+8]
    inv app_identifier, rbx
    mov rcx, rdx
    mov rdx, rax
    mov rdi, r12
    mov rsi, r13
    call fact
3:  cmp qword ptr [rbx+APP_VERSION+8], 0
    je 4f
    lit rdi, rsi, "Version"
    mov rdx, [rbx+APP_VERSION]
    mov rcx, [rbx+APP_VERSION+8]
    call fact
4:  cmp qword ptr [rbx+APP_SIZE], -1
    je 5f
    call sb_begin
    inv sb_size, [rbx+APP_SIZE]
    call sb_peek
    mov rcx, rdx
    mov rdx, rax
    lit rdi, rsi, "Size"
    call fact
5:  call sb_begin
    inv sb_when, [rbx+APP_CHANGED]
    call sb_peek
    mov rcx, rdx
    mov rdx, rax
    lit rdi, rsi, "Updated"
    call fact
    call app_place
    test rax, rax
    jz 6f
    mov r12, rax
    mov r13, rdx
    call sb_begin
    inv sb_tilde, r12, r13
    call sb_peek
    mov rcx, rdx
    mov rdx, rax
    lit rdi, rsi, "Location"
    call fact
6:  mov eax, [col_y]
    add eax, 6*U
    mov [col_y], eax
    call column_line
    add dword ptr [col_y], 15*U
    call one_update
    cmp qword ptr [rbx+APP_SCALABLE], 0
    je 7f
    call one_scale
7:  # why it cannot be deleted, or what is special about it
    mov dword ptr [col_gap], 14*U
    ldstr rdi, rsi, rbx+APP_LOCKED
    mov edx, I_LOCK
    test rsi, rsi
    jnz 71f
    ldstr rdi, rsi, rbx+APP_NOTE
    mov edx, I_INFO
    test rsi, rsi
    jz 72f
71: mov ecx, [pal+P_TEXT3]
    call column_note
72: # what can be done with it
    mov dword ptr [col_gap], 8*U
    mov edx, PLAIN|OFF
    cmp qword ptr [rbx+APP_LOCKED+8], 0
    jne 73f
    mov eax, [pal+P_DANGER]
    mov [button_ink], eax
    inv work_for, rbx
    mov edx, PLAIN|OFF
    test rax, rax
    jnz 73f
    mov edx, PLAIN
73: lit rdi, rsi, "Delete…"
    mov ecx, offset do_delete
    mov r8, rbx
    call column_button
    call app_place
    test rax, rax
    jz 9f
    mov edx, PLAIN
    mov ecx, offset do_reveal
    mov r8, rbx
    lit rdi, rsi, "Show in Files"
    call column_button
9:  done
strs ident_words, "Package", "App ID", "Snap"

# A line of it. rdi, rsi: what, rdx, rcx: the answer
fn fact
    mov r12, rdx
    mov r13, rcx
    line_height 18*U
    push rdi
    push rsi
    style 12*U, REGULAR, P_TEXT3
    pop rsi
    pop rdi
    mov edx, [col_x]
    mov ecx, [col_y]
    call put
    mov eax, [pal+P_TEXT]
    mov [ts_color], eax
    mov edx, [col_x]
    add edx, 76*U
    mov ecx, [col_y]
    mov r8d, [col_w]
    sub r8d, 76*U
    inv put_wrap, r12, r13
    mov ecx, 18*U
    cmp eax, ecx
    cmovl eax, ecx
    line_height 19*U
    call below
    done

# Its version: whether there is a newer one
fn one_update, 2
    mov rbx, [the_app]
    lit rdi, rsi, "Update"
    call section
    inv work_for, rbx
    mov r12, rax
    test rax, rax
    jz 1f
    cmp qword ptr [r12+W_KIND], W_UPDATE
    jne 1f
    inv work_step, r12
    mov rdi, rax
    mov rsi, rdx
    mov edx, -1
    call column_note
    inv work_percent, r12
    mov ecx, 0
    test rax, rax
    cmovs eax, ecx
    mov r13d, eax
    mov ecx, [col_x]
    mov edx, [col_y]
    mov esi, [col_w]
    at ecx, edx, esi, 4*U
    mov edi, r13d
    mov esi, [pal+P_ACCENT]
    call bar
    mov eax, 4*U
    call below
    jmp 9f
1:  mov r13, [rbx+APP_UPDATE]
    test r13, r13
    jz 3f
    call sb_begin
    inv sb_versions, r13
    cmp qword ptr [r13+OFF_DOWNLOAD], 0
    jle 2f
    say_ ", "
    inv sb_size, [r13+OFF_DOWNLOAD]
    say_ " to download"
2:  call sb_peek
    mov rdi, rax
    mov rsi, rdx
    mov edx, I_UPDATE
    mov ecx, [pal+P_ACCENT]
    call column_note
    inv can_update, rbx
    lit rdi, rsi, "Update"
    mov edx, ACCENT
    jnz 21f
    lit rdi, rsi, "Waiting"
    mov edx, ACCENT|OFF
21: mov ecx, offset do_update
    mov r8, rbx
    call column_button
    jmp 9f
3:  mov r12, [rbx+APP_SOURCE]
    cmp r12, SNAP
    jbe 4f
    lit rdi, rsi, "No package manager knows it. It updates itself, or comes from its website."
    jmp 8f
4:  cmp qword ptr [asking+r12*8], 0
    je 5f
    lit rdi, rsi, "Looking for a newer version…"
    mov edx, -1
    call column_note
    jmp 9f
5:  imul r12, r12, CHK_BYTES
    add r12, offset checks
    cmp qword ptr [r12+CHK_KNOWN], 0
    jne 6f
    lit rdi, rsi, "Not looked for yet."
    jmp 8f
6:  lea rdi, [r12+CHK_HELD]
    inv vec_has_str, , [rbx+APP_KEY], [rbx+APP_KEY+8]
    jno 61f
    lit rdi, rsi, "There is a newer version, but apt waits with it: it reaches computers in stages, or something would have to go for it."
    jmp 8f
61: lea rdi, [r12+CHK_ORPHANS]
    inv vec_has_str, , [rbx+APP_KEY], [rbx+APP_KEY+8]
    jno 62f
    lit rdi, rsi, "No package source on this computer has it. It was installed from a file, or its source was switched off, as system upgrades do. Get newer versions from its website."
    jmp 8f
62: call sb_begin
    cmp qword ptr [r12+CHK_PROBLEM+8], 0
    je 7f
    say_ "Could not look for updates. "
    inv sb_str, [r12+CHK_PROBLEM], [r12+CHK_PROBLEM+8]
    call sb_peek
    mov rdi, rax
    mov rsi, rdx
    mov edx, I_ALERT
    mov ecx, [pal+P_WARN]
    call column_note
    jmp 9f
7:  say_ "Up to date. Checked "
    inv sb_when_low, [r12+CHK_AT]
    mov dil, '.'
    call sb_char
    call sb_peek
    mov rdi, rax
    mov rsi, rdx
    mov edx, I_CHECKED
    mov ecx, [pal+P_ACCENT]
    call column_note
    jmp 9f
8:  mov edx, I_INFO
    mov ecx, [pal+P_TEXT3]
    call column_note
9:  call section_end
    done

# Its scale
fn one_scale
    mov rbx, [the_app]
    lit rdi, rsi, "Display scale"
    call section
    mov ecx, [col_x]
    mov edx, [col_y]
    mov esi, [col_w]
    at ecx, edx, esi, 0
    mov eax, [rbx+APP_PERCENT]
    call percent_place
    mov esi, eax
    mov edi, offset percent_words
    mov edx, 3
    mov r8d, offset do_percent
    mov r9, rbx
    call choice_grid
    call below
    lit rdi, rsi, "It follows the scale of the screen. Pick another one if it looks blurred or too large."
    cmp qword ptr [rbx+APP_PERCENT], 0
    je 5f
    mov ecx, [col_x]
    mov edx, [col_y]
    mov esi, [col_w]
    at ecx, edx, esi, 0
    mov esi, [rbx+APP_REACH]
    mov edi, offset reach_words
    mov edx, 2
    mov r8d, offset do_reach
    mov r9, rbx
    call choice_grid
    call below
    call sb_begin
    cmp qword ptr [rbx+APP_REACH], 0
    jne 3f
    say_ "Only this app is shown at "
    inv sb_num, [rbx+APP_PERCENT]
    say_ " %, everything else stays as it is."
    cmp qword ptr [rbx+APP_PERCENT], 100
    jbe 4f
    say_ " If it stays small, try “Whole screen”."
    jmp 4f
3:  say_ "The whole screen is at "
    inv sb_num, [rbx+APP_PERCENT]
    say_ " % while this app is open, and changes back when it closes."
4:  call sb_peek
    mov rdi, rax
    mov rsi, rdx
5:  push rdi
    push rsi
    style 12*U, REGULAR, P_TEXT2
    pop rsi
    pop rdi
    mov edx, 18*U
    call column_text
    mov rax, [rbx+APP_PERCENT]
    or rax, [settles]
    jz 9f
    call when_it_counts
    mov rdi, rax
    mov rsi, rdx
    mov edx, I_INFO
    mov eax, -1
    cmp qword ptr [settles], 0
    cmovne edx, eax
    mov ecx, [pal+P_TEXT3]
    call column_note
9:  call section_end
    done

# ---- nothing is selected ----
# A large number with a line above it. rdi, rsi: that line, rdx: bytes
fn big_number
    mov rbx, rdx
    push rdi
    push rsi
    style 12*U, REGULAR, P_TEXT2
    pop rsi
    pop rdi
    mov edx, [col_x]
    mov ecx, [col_y]
    call put
    style 22*U, SEMIBOLD, P_TEXT
    line_height 30*U
    call sb_begin
    inv sb_size, rbx
    call sb_peek
    mov rdi, rax
    mov rsi, rdx
    mov edx, [col_x]
    mov ecx, [col_y]
    add ecx, 19*U
    call put
    line_height 19*U
    mov eax, 49*U
    call below
    done
# `Debian      1.2 GB`: the text begun stands on the right. edi: source
fn both_ends
    mov ebx, edi
    call sb_peek
    mov r12, rax
    mov r13, rdx
    style 12*U, REGULAR, P_TEXT
    lea eax, [rbx+F_FROM]
    shl eax, 4
    mov edx, [col_x]
    mov ecx, [col_y]
    inv put, [filter_titles+rax], [filter_titles+rax+8]
    mov eax, [pal+P_TEXT2]
    mov [ts_color], eax
    mov edx, [col_x]
    add edx, [col_w]
    mov ecx, [col_y]
    inv put_right, r12, r13
    done

# How much room each source takes
fn overview, 6
    # their sums
    xorps xmm0, xmm0
    movups [rbp+v1], xmm0
    movups [rbp+v3], xmm0
    movups [rbp+v5], xmm0
    mov rax, [apps]
    mov rcx, [rax+VEC_AT]
    mov rdx, [rax+VEC_LEN]
1:  test rdx, rdx
    jz 2f
    mov rax, [rcx]
    add rcx, 8
    dec rdx
    mov rsi, [rax+APP_SIZE]
    test rsi, rsi
    js 1b
    mov rax, [rax+APP_SOURCE]
    add [rbp+v4+rax*8], rsi         # (v4 is the lowest of five)
    jmp 1b
2:  xor eax, eax
    xor r12d, r12d                  # all
    mov r13d, 1                     # the most
3:  mov rcx, [rbp+v4+rax*8]
    add r12, rcx
    cmp r13, rcx
    cmovb r13, rcx
    inc eax
    cmp eax, 5
    jb 3b
    lit rdi, rsi, "Space used by apps"
    mov rdx, r12
    call big_number
    xor ebx, ebx
4:  mov r14, [rbp+v4+rbx*8]
    test r14, r14
    jz 5f
    call sb_begin
    inv sb_size, r14
    mov edi, ebx
    call both_ends
    mov ecx, [col_x]
    mov edx, [col_y]
    add edx, 25*U
    mov esi, [col_w]
    at ecx, edx, esi, 3*U
    mov eax, 1000
    mul r14
    div r13
    mov edi, eax
    mov esi, [pal+P_ACCENT]
    call bar
    mov eax, 28*U
    call below
5:  inc ebx
    cmp ebx, 5
    jb 4b
    add dword ptr [col_y], 4*U
    style 12*U, REGULAR, P_TEXT3
    lit rdi, rsi, "Without their data and shared runtimes. Select an app to see more about it."
    mov edx, 18*U
    call column_text
    done

# What there is to update
fn update_overview, 8
    xorps xmm0, xmm0
    movups [rbp+v1], xmm0
    movups [rbp+v3], xmm0
    movups [rbp+v5], xmm0
    # how many and how many bytes of each source, at v5 and v2: three each
    mov rax, [apps]
    test rax, rax
    jz 3f
    mov rsi, [rax+VEC_AT]
    mov rdi, [rax+VEC_LEN]
1:  test rdi, rdi
    jz 2f
    mov rax, [rsi]
    add rsi, 8
    dec rdi
    mov rax, [rax+APP_UPDATE]
    call 80f
    jmp 1b
2:  mov rax, [parts]
    test rax, rax
    jz 3f
    mov rsi, [rax+VEC_AT]
    mov rdi, [rax+VEC_LEN]
21: test rdi, rdi
    jz 3f
    mov rax, [rsi]
    add rsi, 8
    dec rdi
    call 80f
    jmp 21b
3:  mov rdx, [rbp+v2]
    add rdx, [rbp+v2+8]
    add rdx, [rbp+v2+16]
    lit rdi, rsi, "To download"
    call big_number
    xor ebx, ebx
4:  mov r12, [rbp+v5+rbx*8]
    test r12, r12
    jz 5f
    call sb_begin
    inv sb_num, r12
    mov r13, [rbp+v2+rbx*8]
    test r13, r13
    jz 41f
    say_ " · "
    inv sb_size, r13
41: mov edi, ebx
    call both_ends
    mov eax, 19*U
    call below
5:  inc ebx
    cmp ebx, 3
    jb 4b
    # what went wrong
    xor ebx, ebx
    xor r13d, r13d                  # held back
6:  imul r12, rbx, CHK_BYTES
    add r12, offset checks
    add r13, [r12+CHK_HELD+VEC_LEN]
    cmp qword ptr [r12+CHK_PROBLEM+8], 0
    je 61f
    call sb_begin
    mov eax, ebx
    shl eax, 4
    inv sb_str, [source_names+rax], [source_names+rax+8]
    say_ ": "
    inv sb_str, [r12+CHK_PROBLEM], [r12+CHK_PROBLEM+8]
    call sb_peek
    mov rdi, rax
    mov rsi, rdx
    mov edx, I_ALERT
    mov ecx, [pal+P_WARN]
    call column_note
61: inc ebx
    cmp ebx, 3
    jb 6b
    test r13, r13
    jz 7f
    call sb_begin
    inv sb_num, r13
    cmp r13, 1
    jne 62f
    say_ " more is held back by apt for now."
    jmp 63f
62: say_ " more are held back by apt for now."
63: call sb_peek
    mov rdi, rax
    mov rsi, rdx
    mov edx, I_INFO
    mov ecx, [pal+P_TEXT3]
    call column_note
7:  cmp qword ptr [restart], 0
    je 71f
    lit rdi, rsi, "An update counts from the next start: restart the computer when it suits you."
    mov edx, I_RESTORE
    mov ecx, [pal+P_WARN]
    call column_note
71: add dword ptr [col_y], 4*U
    style 12*U, REGULAR, P_TEXT3
    lit rdi, rsi, "Update single apps in the list, or everything at once: apps, shared parts and the system. Nothing is removed for an update."
    mov edx, 18*U
    call column_text
    done
80: test rax, rax
    jz 81f
    mov rcx, [rax+OFF_SOURCE]
    inc qword ptr [rbp+v5+rcx*8]
    mov rax, [rax+OFF_DOWNLOAD]
    test rax, rax
    js 81f
    add [rbp+v2+rcx*8], rax
81: ret
