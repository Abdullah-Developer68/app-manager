# Draws the window into a file instead of on a screen, for looking at it in tests:
#
#     --draw WIDTH HEIGHT PERCENT FILE [WORD…]
#
# The words: page N (see F_ALL… in ui.inc), settings, select KEY, ask KEY, data, find TEXT, hover X Y, light, dark, details, notice, busy.
# The file gets the pixels alone, four bytes each: blue, green, red, opacity.
.include "macros.inc"
.include "ui.inc"

.set v29x, -48-29*8
.section .bss
.balign 8
s_words: .skip 8                    # those that are left
s_count: .skip 8
s_file: .skip 16
.globl s_ask
s_ask: .skip 8

# → yes and rax, rdx: the next word
fn next_shot
    cmp qword ptr [s_count], 0
    je 9f
    dec qword ptr [s_count]
    mov rax, [s_words]
    add qword ptr [s_words], 8
    mov rdi, [rax]
    mov rbx, rdi
    call len0
    mov rdx, rax
    mov rax, rbx
    test rax, rax
    done
9:  no
fn next_num
    call next_shot
    jno 9f
    inv parse_num, rax, rdx
9:  done

# rdi: how many words, rsi: the words → eax: status to end with
fn draw_to_file, 4
    mov [s_count], rdi
    mov [s_words], rsi
    call next_num
    mov r12, rax
    call next_num
    mov r13, rax
    call next_num
    mov r14, rax
    call next_shot
    ststr s_file, rax, rdx
    call window_init
    imul edi, r14d, 120
    mov eax, edi
    xor edx, edx
    mov ecx, 100
    div ecx
    mov edi, eax
    call set_scale
    shl r12d, 6
    shl r13d, 6
    mov [win_w], r12d
    mov [win_h], r13d
    mov dword ptr [win_margin], SHADOW
    mov dword ptr [win_corner], WINDOW_RADIUS
    mov eax, r12d
    call dev
    mov [fb_w], eax
    mov eax, r13d
    call dev
    mov [fb_h], eax
    imul eax, [fb_w]
    lea rdi, [rax*4]
    call map_private
    mov [fb], rax
    # all of it is waited for
    call scan_here
    call tasks_wait
    call pictures_wanted
    call wallpaper_look
    call tasks_wait
    call draw_frame                 # (so that the places are known)
1:  call next_shot
    jno 8f
    mov rbx, rax
    mov r15, rdx
    if_is rbx, r15, "page", 10f
    if_is rbx, r15, "settings", 11f
    if_is rbx, r15, "select", 12f
    if_is rbx, r15, "ask", 13f
    if_is rbx, r15, "data", 14f
    if_is rbx, r15, "find", 15f
    if_is rbx, r15, "hover", 16f
    if_is rbx, r15, "light", 17f
    if_is rbx, r15, "dark", 18f
    if_is rbx, r15, "notice", 19f
    if_is rbx, r15, "tab", 20f
    if_is rbx, r15, "maximized", 21f
    if_is rbx, r15, "time", 22f
    if_is rbx, r15, "anew", 25f
    if_is rbx, r15, "scroll", 23f
    if_is rbx, r15, "check", 24f
    lit rdi, rsi, "unknown word\n"
    call die
10: call next_num
    mov rdi, rax
    call do_filter
    jmp 7f
11: call do_settings
    jmp 7f
12: call next_shot
    inv app_by_key, rax, rdx
    jz 7f
    inv select, rax
    jmp 7f
13: call next_shot
    inv app_by_key, rax, rdx
    jz 7f
    inv ask, rax
    call tasks_wait
    jmp 7f
14: mov qword ptr [dlg_data], 1
    jmp 7f
15: call do_field
    call next_shot
    inv field_type, rax, rdx
    jmp 7f
16: call next_num
    mov ebx, eax
    call next_num
    mov esi, eax
    mov edi, ebx
    call pointer_at
    call show_tip
    jmp 7f
17: mov dword ptr [pref_look], 2
    jmp 71f
18: mov dword ptr [pref_look], 1
71: call palette
    call wallpaper_look
    call tasks_wait
    jmp 7f
19: lit rdi, rsi, "Spotify was deleted"
    lit rdx, rcx, "253.1 MB of data is in the Trash."
    xor r8d, r8d
    mov r9d, 1
    call notify_user
    lit rdi, rsi, "Brave was not updated"
    lit rdx, rcx, "There is no answer from the internet. Check the connection and try again."
    mov r8d, 1
    xor r9d, r9d
    call notify_user
    jmp 7f
20: mov edi, 1
    call move_focus
    jmp 7f
21: mov dword ptr [win_margin], 0
    mov dword ptr [win_corner], 0
    mov qword ptr [win_max], 1
    jmp 7f
25: mov r13d, 1                     # the pane under it too, as while the window is pulled larger
    jmp 220f
22: # how long it takes, twenty times over
    xor r13d, r13d
220: call ticks_us
    mov r12, rax
    mov ebx, 20
221: test r13d, r13d
    jz 222f
    mov dword ptr [ground_key], 0
222: call draw_frame
    dec ebx
    jnz 221b
    call ticks_us
    sub rax, r12
    xor edx, edx
    mov ecx, 20
    div rcx
    mov r12, rax
    call sb_begin
    inv sb_num, r12
    say_ " us for a picture\n"
    inv sb_flush, 1
    call sb_end
    jmp 1b
23: call next_num
    shl rax, 6
    mov [scroll], rax
    jmp 7f
24: inv look_for_updates, 7, 0
    call tasks_wait
7:  call draw_frame
    call draw_frame
    jmp 1b
8:  call draw_frame
    mov eax, [fb_w]
    imul eax, [fb_h]
    lea rcx, [rax*4]
    inv write_file, [s_file], [s_file+8], [fb], rcx, 0
    xor eax, eax
    done

# As if the pointer were there. edi, esi: pixels
fn pointer_at
    mov ebx, esi
    mov eax, edi
    imul eax, eax, 7680
    xor edx, edx
    div dword ptr [screen_scale]
    lea edi, [rax*4]
    imul eax, ebx, 7680
    xor edx, edx
    div dword ptr [screen_scale]
    lea esi, [rax*4]
    call point_is
    mov qword ptr [pointer_in], 1
    call hover
    done
# Finds the applications in this process
fn scan_here
    call scan_begin
    call tasks_wait
    done
# Until no process is at work any more
fn tasks_wait, 30
1:  lea rdi, [rbp+v29x]
    call tasks_poll
    mov r12, rax
    lea rbx, [rbp+v29x]
    sub r12, rbx
    shr r12, 3
    jz 9f
    inv poll, rbx, r12, -1
2:  cmp word ptr [rbx+6], 0
    je 3f
    mov edi, [rbx]
    call task_event
    jmp 1b
3:  add rbx, 8
    dec r12
    jnz 2b
    jmp 1b
9:  call reap
    done

# rdi: all of `fb`, once
fn draw_frame
    mov dword ptr [clip], 0
    mov dword ptr [clip+4], 0
    mov eax, [fb_w]
    mov [clip+8], eax
    mov eax, [fb_h]
    mov [clip+12], eax
    call frame_begin
    call draw_window
    call frame_end
    done

# --keys FILE LAYOUTS: what each key means in the keymap in this file, for comparing with what xkbcommon says: layout, modifiers, key,
# meaning (base 16)
.section .rodata
key_mods: .byte 0, 1, 2, 3, 4, 16, 17, 128, 129, 130, 8, 255
fn list_keys, 2
    mov [s_count], rdi
    mov [s_words], rsi
    call next_shot
    inv read_file, rax, rdx
    mov [map_text], rax
    mov [map_len], rdx
    call map_parts
    call next_num
    mov [rbp+v0], rax
    call sb_begin
    xor r12d, r12d
1:  mov r13d, offset key_mods
2:  movzx eax, byte ptr [r13]
    cmp eax, 255
    je 5f
    mov [mods], eax
    mov r14d, 1
3:  lea edi, [r14+8]
    call key_find
    mov ebx, 0
    jno 4f
    mov edi, r12d
    call key_means
    mov ebx, eax
4:  inv sb_num, r12
    mov dil, 32
    call sb_char
    movzx edi, byte ptr [r13]
    call sb_num
    mov dil, 32
    call sb_char
    inv sb_num, r14
    mov dil, 32
    call sb_char
    mov edi, ebx
    call sb_num
    mov dil, 10
    call sb_char
    inc r14d
    cmp r14d, 120
    jb 3b
    inc r13
    jmp 2b
5:  inc r12d
    cmp r12, [rbp+v0]
    jb 1b
    inv sb_flush, 1
    call sb_end
    xor eax, eax
    done
