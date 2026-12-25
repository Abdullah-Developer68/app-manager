# A display scale of its own for one application.
#
# The choice lives in the application's launcher and nowhere else: each `Exec` line is led by a small script, which hands the command to
# `app-manager-asm-scale`. A launcher in the home folder is changed in place. One that belongs to a package is copied there first, where
# the desktop prefers it; the copy remembers its original, so it can follow updates and go away again.
.include "macros.inc"

.section .rodata.text
script_text:
    .ascii "#!/bin/sh\n"
    .ascii "# Written by App Manager (Assembly), for the launchers of apps with their own display scale.\n"
    .ascii "# It starts them as usual once App Manager is no longer installed.\n"
    .ascii "[ -x /usr/libexec/app-manager-asm-scale ] && exec /usr/libexec/app-manager-asm-scale \"$@\"\n"
    .ascii "while [ \"$1\" != -- ]; do shift; done\n"
    .ascii "shift\n"
    .ascii "exec \"$@\"\n"
.set SCRIPT_LEN, . - script_text

# Where the copy says what it is a copy of. The other two are those of the App Manager that is not written in assembly.
strs original_keys, "X-AppManagerAsm-Original", "X-AppManager-Original", "X-AppTerminator-Original"
# Where `DBusActivatable=true` goes meanwhile: it makes the desktop skip the `Exec` line.
strs activatable_keys, "X-AppManagerAsm-DBusActivatable", "X-AppManager-DBusActivatable", "X-AppTerminator-DBusActivatable"
strs reaches, "app", "screen"

.section .bss
.balign 8
want_percent: .skip 8               # 0: no scale of its own
want_reach: .skip 8

# → rax, rdx: the script the launchers go through
fn script_path
    lit rdx, rcx, "app-manager-asm/app-manager/scaled"
    inv join, [data], [data+8]
    done
# → yes once it is there
fn write_script
    call script_path
    mov r12, rax
    mov r13, rdx
    inv read_file, r12, r13
    test rax, rax
    jz 1f
    inv str_eq, rax, rdx, "offset script_text", SCRIPT_LEN
    jyes 2f
1:  inv write_file, r12, r13, "offset script_text", SCRIPT_LEN, 0755
2:  done

# rdi, rsi: path: adds it as it has to be written in an `Exec` line
fn sb_quoted
    mov r12, rdi
    lea r13, [rdi+rsi]
    mov rbx, rdi
1:  cmp rbx, r13
    jae 7f
    mov rdi, rbx
    call utf8_get
    add rbx, rdx
    mov r14d, eax
    call is_alnum
    jyes 1b
    cmp r14d, 0x80
    jae 2f
    lit rdi, rsi, "/._-+@:,"
    mov dl, r14b
    call find_byte
    cmp rax, -1
    jne 1b
2:  # Quoting rules first, then those of any value in the file: a backslash is doubled twice.
    mov dil, '"'
    call sb_char
3:  cmp r12, r13
    jae 6f
    movzx ebx, byte ptr [r12]
    inc r12
    cmp bl, 92
    jne 4f
    mov dil, 92
    call sb_char
    call sb_char
    call sb_char
    call sb_char
    jmp 3b
4:  cmp bl, '%'
    jne 41f
    say_ "%%"
    jmp 3b
41: cmp bl, '"'
    je 42f
    cmp bl, '`'
    je 42f
    cmp bl, '$'
    jne 5f
42: mov dil, 92
    call sb_char
    call sb_char
5:  mov edi, ebx
    call sb_char
    jmp 3b
6:  mov dil, '"'
    call sb_char
    done
7:  mov rsi, r13
    sub rsi, r12
    inv sb_str, r12
    done

# rdi, rsi: value of an `Exec` line → rax, rdx: what comes after the lead, if there is one
strs leads, "app-manager/scaled", "app-terminator/scaled"
fn without_lead
    mov r12, rdi
    mov r13, rsi
    mov ebx, offset leads
1:  cmp qword ptr [rbx], 0
    je 9f
    inv str_find, r12, r13, [rbx], [rbx+8]
    cmp rax, -1
    jne 2f
11: add rbx, 16
    jmp 1b
2:  mov r14, rax
    # it has to be the program itself: nothing but its path in front of it
    cmp byte ptr [r12], '"'
    je 4f
    xor ecx, ecx
3:  cmp rcx, r14
    jae 4f
    movzx eax, byte ptr [r12+rcx]
    cmp al, 32
    je 11b
    lea edx, [rax-9]
    cmp edx, 5
    jb 11b
    inc rcx
    jmp 3b
4:  lea rdi, [r12+r14]
    mov rsi, r13
    sub rsi, r14
    lit rdx, rcx, " -- "
    call str_find
    cmp rax, -1
    je 9f
    lea rax, [rax+r14+4]
    mov rdx, r13
    sub rdx, rax
    add rax, r12
    done
9:  mov rax, r12
    mov rdx, r13
    done

# rdi, rsi: text of a launcher, rdx, rcx: where a copy came from, or an empty string
# → rax, rdx: the text with the wanted scale in every `Exec` line, or without any
fn rewrite, 10
    .set k_end, v3                  # the line's own end
    .set k_line, v4
    .set k_len, v5
    .set k_orig, v7
    .set k_noted, v8
    .set k_text, v9
    mov r12, rdi
    lea r13, [rdi+rsi]
    ststr rbp+k_orig, rdx, rcx
    mov qword ptr [rbp+k_noted], 0
    call sb_begin
1:  cmp r12, r13
    jae 9f
    # a line, its end included
    mov [rbp+k_line], r12
    mov rsi, r13
    sub rsi, r12
    inv find_byte, r12, , 10
    lea rcx, [rax+1]
    cmp rax, -1
    jne 2f
    mov rcx, r13
    sub rcx, r12
2:  mov [rbp+k_len], rcx
    lea rbx, [r12+rcx]              # end of the line
    mov r14, rbx                    # end of what is on it
21: cmp r14, r12
    jbe 22f
    cmp byte ptr [r14-1], 10
    je 23f
    cmp byte ptr [r14-1], 13
    jne 22f
23: dec r14
    jmp 21b
22: mov [rbp+k_end], r14
    mov rsi, r14
    sub rsi, r12
    inv find_byte, r12, , '='
    cmp rax, -1
    je 6f
    mov r15, rax
    inv trim, r12, r15
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    lea rdi, [r12+r15+1]
    mov rsi, r14
    sub rsi, rdi
    call trim_start
    mov r12, rax                    # the value
    mov r15, rdx
    if_is [rbp+v0], [rbp+v1], "Exec", 3f
    cmp qword ptr [want_percent], 0
    je 25f
    if_is [rbp+v0], [rbp+v1], "DBusActivatable", 24f
    # (a key of another App Manager would only confuse it)
    inv in_table, [rbp+v0], [rbp+v1], "offset original_keys"
    jyes 8f
    jmp 6f
24: say_ "X-AppManagerAsm-DBusActivatable="
    jmp 26f
25: inv in_table, [rbp+v0], [rbp+v1], "offset activatable_keys"
    jno 6f
    say_ "DBusActivatable="
26: inv sb_str, r12, r15
    jmp 5f
3:  test r15, r15
    jz 6f
    inv without_lead, r12, r15
    mov [rbp+k_text], rax
    mov [rbp+v2], rdx
    cmp qword ptr [want_percent], 0
    jne 4f
    cmp rax, r12
    je 6f
    say_ "Exec="
    jmp 41f
4:  say_ "Exec="
    call script_path
    inv sb_quoted, rax, rdx
    mov dil, 32
    call sb_char
    inv sb_num, [want_percent]
    mov dil, 32
    call sb_char
    mov rax, [want_reach]
    shl eax, 4
    inv sb_str, [reaches+rax], [reaches+rax+8]
    say_ " -- "
41: inv sb_str, [rbp+k_text], [rbp+v2]
5:  # and the line's own end
    mov rsi, rbx
    sub rsi, r14
    inv sb_str, r14
    jmp 7f
6:  inv sb_str, [rbp+k_line], [rbp+k_len]
7:  cmp qword ptr [rbp+k_orig+8], 0
    je 8f
    cmp qword ptr [rbp+k_noted], 0
    jne 8f
    mov rsi, [rbp+k_end]
    sub rsi, [rbp+k_line]
    inv trim, [rbp+k_line]
    if_is rax, rdx, "[Desktop Entry]", 71f
    jmp 8f
71: mov qword ptr [rbp+k_noted], 1
    say_ "X-AppManagerAsm-Original="
    inv sb_str, [rbp+k_orig], [rbp+k_orig+8]
    mov dil, 10
    call sb_char
8:  mov r12, rbx
    jmp 1b
9:  call sb_end
    done

# rdi, rsi: text of a launcher → rax, rdx: what it is a copy of, or 0. rcx: 1 if the copy is ours, not the other App Manager's
fn original_of, 4
    mov rdx, rsi
    mov rsi, rdi
    lea rdi, [rbp+v3]
    call cursor_init
1:  lea rdi, [rbp+v3]
    call next_line
    jno 9f
    cmp rdx, 14
    jb 1b
    cmp word ptr [rax], 0x2d58      # X-
    jne 1b
    mov r12, rax
    mov r13, rdx
    inv find_byte, r12, r13, '='
    cmp rax, -1
    je 1b
    mov r14, rax
    inv trim, r12, r14
    mov rdi, rax
    mov rsi, rdx
    mov ebx, offset original_keys
2:  cmp qword ptr [rbx], 0
    je 1b
    push rdi
    push rsi
    inv str_eq, , , [rbx], [rbx+8]
    pop rsi
    pop rdi
    jyes 3f
    add rbx, 16
    jmp 2b
3:  lea rdi, [r12+r14+1]
    mov rsi, r13
    sub rsi, r14
    dec rsi
    call trim
    xor ecx, ecx
    cmp rbx, offset original_keys
    sete cl
    test rax, rax
    done
9:  no

# rdi, rsi: path, rdx, rcx: text, r8: permissions, or 0 to keep them → yes if it was written. A launcher that is a link stays one.
fn write_launcher, 2
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    mov [rbp+v0], r8
    call realpath
    test rax, rax
    jz 1f
    mov r12, rax
    mov r13, rdx
1:  inv write_file, r12, r13, r14, r15, [rbp+v0]
    jyes 2f
    call sb_begin
    say_ "Could not write "
    inv sb_tilde, r12, r13
    call sb_end
    ststr error, rax, rdx
    no
2:  yes

# rdi, rsi: path of a launcher → rax, rdx: the launcher the desktop uses instead of it, or itself; r8, r9: its name below `applications`;
# 0 if another application's launcher of the same name hides it
fn used_instead, 6
    mov r12, rdi
    mov r13, rsi
    mov rbx, [data_dirs+VEC_AT]
    mov r14, [data_dirs+VEC_LEN]
1:  test r14, r14
    jz 9f
    lit rdx, rcx, "applications"
    inv join, [rbx], [rbx+8]
    mov r15, rdx
    mov rcx, rdx
    inv path_under, r12, r13, rax
    jyes 2f
    add rbx, 16
    dec r14
    jmp 1b
2:  lea rax, [r12+r15+1]
    mov [rbp+v0], rax               # the name
    mov rax, r13
    sub rax, r15
    dec rax
    mov [rbp+v1], rax
    # the first place that has one of this name
    mov rbx, [data_dirs+VEC_AT]
    mov r14, [data_dirs+VEC_LEN]
3:  test r14, r14
    jz 9f
    lit rdx, rcx, "applications"
    inv join, [rbx], [rbx+8]
    inv join, rax, rdx, [rbp+v0], [rbp+v1]
    mov [rbp+v2], rax
    mov [rbp+v3], rdx
    inv exists, rax, rdx
    jyes 4f
    add rbx, 16
    dec r14
    jmp 3b
4:  inv str_eq, [rbp+v2], [rbp+v3], r12, r13
    jyes 5f
    # (a copy made since the applications were listed is not among them yet)
    inv read_file, [rbp+v2], [rbp+v3]
    test rax, rax
    jz 9f
    inv original_of, rax, rdx
    jz 9f
    mov rdi, rax
    mov rsi, rdx
    inv str_eq, , , r12, r13
    jno 9f
5:  mov r8, [rbp+v0]
    mov r9, [rbp+v1]
    mov rax, [rbp+v2]
    mov rdx, [rbp+v3]
    test rax, rax
    done
9:  no

# rdi: application, rsi: percent or 0 for none of its own, rdx: 0 only the application, 1 the whole screen → yes; no with an `error`.
# It counts from the next time the application starts.
fn scale_set, 10
    .set c_done, v0                 # list of those changed
    .set c_path, v2
    .set c_name, v4
    .set c_text, v6
    .set c_home, v8
    mov r14, rdi
    mov [want_percent], rsi
    mov [want_reach], rdx
    mov edi, 16
    call vec_new
    mov [rbp+c_done], rax
    lit rdx, rcx, "applications"
    inv join, [data], [data+8]
    ststr rbp+c_home, rax, rdx
    mov rbx, [r14+APP_LAUNCHERS+VEC_AT]
    mov r15, [r14+APP_LAUNCHERS+VEC_LEN]
1:  test r15, r15
    jz 8f
    inv used_instead, [rbx], [rbx+8]
    jz 7f
    ststr rbp+c_path, rax, rdx
    ststr rbp+c_name, r8, r9
    mov rsi, rax
    inv vec_add_new, [rbp+c_done]
    jno 7f
    cmp qword ptr [want_percent], 0
    je 2f
    call write_script
    jyes 2f
    fail_ "Could not write the script that starts apps at their scale"
2:  inv read_file, [rbp+c_path], [rbp+c_path+8]
    test rax, rax
    jnz 3f
    call sb_begin
    say_ "Could not read "
    inv sb_tilde, [rbp+c_path], [rbp+c_path+8]
    call sb_end
    ststr error, rax, rdx
    no
3:  ststr rbp+c_text, rax, rdx
    inv path_under, [rbp+c_path], [rbp+c_path+8], [rbp+c_home], [rbp+c_home+8]
    jyes 4f
    # one of a package: a copy in the home folder
    cmp qword ptr [want_percent], 0
    je 7f
    inv rewrite, [rbp+c_text], [rbp+c_text+8], [rbp+c_path], [rbp+c_path+8]
    mov r12, rax
    mov r13, rdx
    inv join, [rbp+c_home], [rbp+c_home+8], [rbp+c_name], [rbp+c_name+8]
    inv write_launcher, rax, rdx, r12, r13, 0644
    jyes 7f
    jmp 99f
4:  inv original_of, [rbp+c_text], [rbp+c_text+8]
    jz 6f
    mov r12, rax
    mov r13, rdx
    cmp qword ptr [want_percent], 0
    jne 5f
    inv unlink_path, [rbp+c_path], [rbp+c_path+8]
    test rax, rax
    jz 7f
    fail_ "Could not remove the copy of its launcher"
5:  # from what the original says now, if it is still there
    inv read_file, r12, r13
    test rax, rax
    jz 6f
    inv rewrite, rax, rdx, r12, r13
    jmp 61f
6:  inv rewrite, [rbp+c_text], [rbp+c_text+8], 0, 0
61: mov r12, rax
    mov r13, rdx
    inv str_eq, r12, r13, [rbp+c_text], [rbp+c_text+8]
    jyes 7f
    inv write_launcher, [rbp+c_path], [rbp+c_path+8], r12, r13, 0
    jno 99f
7:  add rbx, 16
    dec r15
    jmp 1b
8:  mov rax, [rbp+c_done]
    cmp qword ptr [rax+VEC_LEN], 0
    je 9f
    yes
9:  call sb_begin
    inv sb_str, [r14+APP_NAME], [r14+APP_NAME+8]
    say_ " has no launcher that could hold its scale."
    call sb_end
    ststr error, rax, rdx
99: no

# Brings our copies of launchers in line with their originals: applications get updated and removed without App Manager, too.
# → yes if anything changed
fn scale_refresh
    xor r14d, r14d
    xor edi, edi
    call launchers_locale
    mov edi, 16
    call vec_new
    mov r15, rax
    lit rdx, rcx, "applications"
    inv join, [data], [data+8]
    inv launcher_files, rax, rdx, r15
    mov rbx, [r15+VEC_AT]
    mov r15, [r15+VEC_LEN]
1:  test r15, r15
    jz 9f
    inv refresh_one, [rbx], [rbx+8]
    or r14, rax
    add rbx, 16
    dec r15
    jmp 1b
9:  mov rax, r14
    test rax, rax
    done
# rdi, rsi: one launcher → yes if it changed
fn refresh_one, 6
    ststr rbp+v4, rdi, rsi
    inv path_under, , , [data], [data+8]
    jno 7f
    inv read_file, [rbp+v4], [rbp+v4+8]
    test rax, rax
    jz 7f
    mov r12, rax
    mov r13, rdx
    inv original_of, r12, r13
    jz 7f
    test ecx, ecx
    jz 7f
    mov [rbp+v1], rax
    mov [rbp+v2], rdx
    inv read_file, rax, rdx
    test rax, rax
    jnz 3f
    # Its application is gone. (A folder that cannot be seen at all, such as an unmounted disk, says nothing.)
    inv exists, [rbp+v1], [rbp+v2]
    jyes 7f
    inv path_parent, [rbp+v1], [rbp+v2]
    inv exists, rax, rdx
    jno 7f
    inv unlink_path, [rbp+v4], [rbp+v4+8]
    yes
3:  mov r14, rax
    mov rbx, rdx
    inv parse_launcher, [rbp+v4], [rbp+v4+8], r12, r13
    jz 7f
    mov rcx, [rax+LAU_PERCENT]
    mov [want_percent], rcx
    mov rcx, [rax+LAU_REACH]
    mov [want_reach], rcx
    inv rewrite, r14, rbx, [rbp+v1], [rbp+v2]
    mov r14, rax
    mov rbx, rdx
    inv str_eq, r14, rbx, r12, r13
    jyes 7f
    inv write_launcher, [rbp+v4], [rbp+v4+8], r14, rbx, 0
    yes
7:  no
