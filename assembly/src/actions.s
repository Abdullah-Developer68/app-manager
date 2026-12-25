# What clicks and keys do. Those for a click get what stands beside them in the zone in rdi.
.include "macros.inc"
.include "ui.inc"

.set LOW, 48                        # a choice is in the bits above: see `segmented`

leaf do_filter
    mov [filter], rdi
    mov qword ptr [on_settings], 0
    mov qword ptr [scroll], 0
    sub rsp, 8
    call update_rows
    add rsp, 8
    jmp damage_all
leaf do_settings
    mov qword ptr [on_settings], 1
    jmp damage_all
leaf do_details
    xor dword ptr [pref_details], 1
    sub rsp, 8
    call prefs_save
    add rsp, 8
    jmp damage_all
leaf do_sort
    cmp [sort_column], rdi
    je 1f
    mov [sort_column], rdi
    mov qword ptr [sort_reversed], 0
    jmp 2f
1:  xor qword ptr [sort_reversed], 1
2:  sub rsp, 8
    call update_rows
    add rsp, 8
    jmp damage_all
# F5 and the button: looks again for what the page shows
fn do_refresh
    cmp qword ptr [filter], F_UPDATES
    jne 1f
    cmp qword ptr [on_settings], 0
    jne 1f
    call asking_any
    test rax, rax
    jnz 9f
    # (an update that is running gets the package lists itself, and has them locked)
    xor esi, esi
    cmp qword ptr [working], 0
    sete sil
    mov edi, 7
    call look_for_updates
    done
1:  call rescan
9:  done
leaf do_update_all
    mov edi, W_ALL
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    jmp enqueue
leaf do_update
    mov rsi, rdi
    mov edi, W_UPDATE
    xor edx, edx
    xor ecx, ecx
    jmp enqueue
leaf do_stop
    mov rax, [rdi+W_JOB]
    test rax, rax
    jz 1f
    mov qword ptr [rax+JOB_STOP], 1
1:  jmp damage_all
leaf do_select
    mov qword ptr [focus], 0
    jmp select
fn do_delete
    mov rbx, rdi
    call select
    inv ask, rbx
    done
# The scale: rdi: application, and which choice
fn do_percent
    mov rbx, rdi
    shr rbx, LOW
    shl rdi, 64-LOW
    shr rdi, 64-LOW
    xor esi, esi
    test ebx, ebx
    jz 1f
    imul esi, ebx, 25
    add esi, 75
1:  mov edx, [rdi+APP_REACH]
    call change_scale
    done
leaf do_reach
    mov rdx, rdi
    shr rdx, LOW
    shl rdi, 64-LOW
    shr rdi, 64-LOW
    mov esi, [rdi+APP_PERCENT]
    jmp change_scale
leaf do_turn
    mov edx, [rdi+APP_REACH]
    xor edx, 1
    mov esi, [rdi+APP_PERCENT]
    jmp change_scale
leaf do_unscale
    xor esi, esi
    xor edx, edx
    jmp change_scale
# The settings: rdi: where the choice is kept, and which
fn do_choice
    mov rax, rdi
    shr rax, LOW
    mov edi, edi
    mov [rdi], eax
    call prefs_save
    call look_changed
    done
leaf do_choose
    mov dword ptr [pref_details], 1
    sub rsp, 8
    call prefs_save
    add rsp, 8
    xor edi, edi
    jmp do_filter
leaf do_dismiss
    jmp notice_away
leaf do_field
    mov qword ptr [focus], offset do_field
    mov qword ptr [focus+8], 0
    jmp damage_all
leaf do_clear
    mov qword ptr [focus], offset do_field
    mov qword ptr [focus+8], 0
    jmp field_clear

# ---- the dialog ----
leaf do_dialog_close
    jmp dialog_close
leaf do_dialog_delete
    jmp dialog_confirm
leaf do_dialog_data
    mov [dlg_data], rdi
    jmp damage_all
leaf do_tick
    add rdi, [dlg_ticks]
    xor byte ptr [rdi], 1
    jmp damage_all

# ---- other programs ----
# Starts a program and leaves it alone. rdi: its words
fn launch
    mov rbx, rdi
    call fork
    jnz 9f
    # (a child of a child: nobody has to wait for it)
    sys 112
    call fork
    jnz 8f
    xor edi, edi
    call proc_env
    inv exec, rbx, rax
8:  xor edi, edi
    call exit
9:  js 1f
    mov rdi, rax
    call wait_for
1:  done
fn do_open_trash
    mov rbx, rdi
    call argv_begin
    arg_lit "gio"
    arg_lit "open"
    arg_lit "trash:///"
    call argv_end
    inv launch, rax
    done
# Shows where an application is, in Files
fn do_reveal
    call app_place
    test rax, rax
    jz 9f
    mov r12, rax
    mov r13, rdx
    # as an address: what is not a letter, a digit or one of a few signs is written as its number
    call sb_begin
    say_ "['file://"
1:  test r13, r13
    jz 4f
    movzx ebx, byte ptr [r12]
    inc r12
    dec r13
    lea eax, [rbx-'0']
    cmp eax, 9
    jbe 3f
    mov eax, ebx
    or eax, 32
    sub eax, 'a'
    cmp eax, 25
    jbe 3f
    cmp ebx, '/'
    je 3f
    cmp ebx, '.'
    je 3f
    cmp ebx, '-'
    je 3f
    cmp ebx, '_'
    je 3f
    mov dil, '%'
    call sb_char
    mov eax, ebx
    shr eax, 4
    mov dil, [hex+rax]
    call sb_char
    and ebx, 15
    mov dil, [hex+rbx]
    call sb_char
    jmp 1b
3:  mov dil, bl
    call sb_char
    jmp 1b
4:  say_ "']"
    call sb_end
    mov r12, rax
    mov r13, rdx
    call argv_begin
    arg_lit "gdbus"
    arg_lit "call"
    arg_lit "--session"
    arg_lit "--dest"
    arg_lit "org.freedesktop.FileManager1"
    arg_lit "--object-path"
    arg_lit "/org/freedesktop/FileManager1"
    arg_lit "--method"
    arg_lit "org.freedesktop.FileManager1.ShowItems"
    arg_str r12, r13
    arg_lit ""
    call argv_end
    inv launch, rax
9:  done
.section .rodata
hex: .ascii "0123456789ABCDEF"

# ---- closing ----
# While something is being installed or deleted the window is put away instead, and closes when that is done.
leaf do_close
    cmp qword ptr [working], 0
    jne 1f
    mov qword ptr [quit], 1
    ret
1:  mov qword ptr [close_when_done], 1
    jmp do_minimize

# Escape: closes whatever is on top
fn go_back
    cmp qword ptr [dialog_open], 0
    je 1f
    call dialog_close
    jmp 9f
1:  cmp qword ptr [on_settings], 0
    je 2f
    mov qword ptr [on_settings], 0
    jmp 9f
2:  cmp qword ptr [query_len], 0
    je 3f
    call field_clear
    jmp 9f
3:  call select_none
    mov qword ptr [focus], 0
9:  call damage_all
    done

# Tab: edi: 1 to the next thing the keyboard can get to, -1 to the one before. While the dialog is open it stays inside: Enter must never
# press a button behind it.
fn move_focus
    mov r12d, edi
    # behind the last wall
    xor r13d, r13d
    xor ecx, ecx
1:  cmp rcx, [zone_count]
    jae 2f
    mov eax, ecx
    shl eax, 6
    inc ecx
    test dword ptr [zones+rax+Z_FLAGS], Z_WALL
    jz 1b
    mov r13d, ecx
    jmp 1b
2:  # where it is now
    mov ebx, r13d
3:  cmp rbx, [zone_count]
    jae 4f
    mov eax, ebx
    shl eax, 6
    mov rcx, [zones+rax+Z_DO]
    cmp rcx, [focus]
    jne 31f
    mov rcx, [zones+rax+Z_ARG]
    cmp rcx, [focus+8]
    je 5f
31: inc ebx
    jmp 3b
4:  lea ebx, [r13-1]                # nowhere: the first one, or the last
    test r12d, r12d
    jns 5f
    mov ebx, [zone_count]
5:  mov r14d, [zone_count]
    sub r14d, r13d                  # at most once around
    jle 9f
6:  add ebx, r12d
    cmp ebx, r13d
    jge 61f
    mov ebx, [zone_count]
    dec ebx
61: cmp ebx, [zone_count]
    jl 62f
    mov ebx, r13d
62: mov eax, ebx
    shl eax, 6
    test dword ptr [zones+rax+Z_FLAGS], Z_TAB
    jnz 7f
    dec r14d
    jnz 6b
    done
7:  mov rcx, [zones+rax+Z_DO]
    mov [focus], rcx
    mov rcx, [zones+rax+Z_ARG]
    mov [focus+8], rcx
    mov qword ptr [focus_seen], 1
    call damage_all
9:  done
# Enter and space press what has the keyboard → yes if there is something
fn press_focus
    cmp qword ptr [focus], 0
    je 9f
    xor ebx, ebx
1:  cmp rbx, [zone_count]
    jae 9f
    mov eax, ebx
    shl eax, 6
    inc ebx
    mov rcx, [zones+rax+Z_DO]
    cmp rcx, [focus]
    jne 1b
    mov rdi, [zones+rax+Z_ARG]
    cmp rdi, [focus+8]
    jne 1b
    call rcx
    yes
9:  no

# A key. edi: which (an X keysym), esi: 1 shift, 4 control, 8 alt; rdx, rcx: the text it writes
fn key_pressed
    mov ebx, edi
    mov r12d, esi
    mov r13, rdx
    mov r14, rcx
    cmp ebx, 0xff09                 # tab
    je 10f
    cmp ebx, 0xfe20
    je 11f
    cmp ebx, 0xff1b                 # escape
    je 12f
    cmp ebx, 0xffbe+4               # F5
    je 13f
    test r12d, 4
    jz 1f
    mov eax, ebx
    cmp eax, 'A'
    jb 2f
    cmp eax, 'Z'
    ja 2f
    or eax, 32
2:  cmp eax, 'f'
    je 14f
    cmp eax, 'r'
    je 13f
    cmp eax, ','
    je 15f
    cmp eax, 'w'
    je 16f
    cmp eax, 'q'
    je 16f
1:  cmp qword ptr [focus], offset do_field
    jne 3f
    cmp qword ptr [dialog_open], 0
    jne 3f
    inv field_key, rbx, r12
    jyes 9f
    test r12d, 12
    jnz 5f
    test r14, r14
    jz 5f
    cmp byte ptr [r13], 32
    jb 5f
    cmp byte ptr [r13], 127
    je 5f
    inv field_type, r13, r14
    jmp 9f
3:  cmp ebx, 0xff0d                 # enter
    je 4f
    cmp ebx, 0xff8d
    je 4f
    cmp ebx, 32
    jne 5f
4:  test r12d, 12
    jnz 5f
    mov qword ptr [focus_seen], 1
    call press_focus
    done
5:  cmp ebx, 0xff52                 # up
    je 17f
    cmp ebx, 0xff54                 # down
    je 18f
    cmp ebx, 0xffff                 # delete
    je 19f
9:  done
10: mov edi, 1
    test r12d, 1
    jz 101f
11: mov edi, -1
101: call move_focus
    done
12: call go_back
    done
13: call do_refresh
    done
14: cmp qword ptr [dialog_open], 0
    jne 9b
    call do_field
    done
15: cmp qword ptr [dialog_open], 0
    jne 9b
    call do_settings
    done
16: call do_close
    done
17: mov edi, -1
    jmp 181f
18: mov edi, 1
181: cmp qword ptr [dialog_open], 0
    jne 9b
    call step_selected
    done
19: cmp qword ptr [dialog_open], 0
    jne 9b
    cmp qword ptr [focus], offset do_field
    je 9b
    inv app_by_key, [sel_key], [sel_key+8]
    test rax, rax
    jz 9b
    inv ask, rax
    done
