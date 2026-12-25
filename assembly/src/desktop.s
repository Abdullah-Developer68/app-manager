# Launchers: the `.desktop` files behind the applications menu.
.include "macros.inc"

.section .bss
.balign 8
loc_full: .skip 16                  # `pt_BR` of `pt_BR.UTF-8`
loc_lang: .skip 16                  # `pt`

# Prepares for the names in the user's language. edi: 0 to read the untranslated ones only
fn launchers_locale
    mov qword ptr [loc_full+8], 0
    mov qword ptr [loc_lang+8], 0
    test edi, edi
    jz 9f
    mov r12, [locale]
    mov r13, [locale+8]
    inv find_byte, r12, r13, '.'
    cmp rax, -1
    je 1f
    mov r13, rax
1:  inv find_byte, r12, r13, '@'
    cmp rax, -1
    je 2f
    mov r13, rax
2:  ststr loc_full, r12, r13
    inv find_byte, r12, r13, '_'
    cmp rax, -1
    je 3f
    mov r13, rax
3:  ststr loc_lang, r12, r13
9:  done

# rdi, rsi: the tag in `Name[tag]` → eax: 0 not for this user, 1 the untranslated text, then better and better
fn locale_rank
    test rsi, rsi
    jz 1f
    mov r12, rdi
    mov r13, rsi
    inv str_eq, r12, r13, [loc_full], [loc_full+8]
    jyes 3f
    inv str_eq, r12, r13, [loc_lang], [loc_lang+8]
    jyes 2f
    xor eax, eax
    done
1:  mov eax, 1
    done
2:  mov eax, 2
    done
3:  mov eax, 3
    done

# rdi, rsi: a value → rax, rdx: what it stands for (`\s` is a space…)
fn unescape
    mov r12, rdi
    mov r13, rsi
    inv find_byte, r12, r13, 92
    cmp rax, -1
    jne 1f
    mov rax, r12
    mov rdx, r13
    done
1:  add r13, r12
    call sb_begin
2:  cmp r12, r13
    jae 9f
    movzx edi, byte ptr [r12]
    inc r12
    cmp dil, 92
    jne 5f
    cmp r12, r13
    jae 5f
    movzx ebx, byte ptr [r12]
    inc r12
    mov edi, 32
    cmp bl, 's'
    je 5f
    mov edi, 10
    cmp bl, 'n'
    je 5f
    mov edi, 9
    cmp bl, 't'
    je 5f
    mov edi, 13
    cmp bl, 'r'
    je 5f
    mov edi, 92
    cmp bl, 92
    je 5f
    call sb_char
    mov edi, ebx
5:  call sb_char
    jmp 2b
9:  call sb_end
    done

# rdi, rsi: an `Exec` line, rdx: list for its words. Follows its quoting rules and drops field codes such as `%U`.
fn split_exec, 1
    mov r12, rdi
    lea r13, [rdi+rsi]
    mov r14, rdx
    xor r15d, r15d                  # in quotes
    xor ebx, ebx                    # there is a word, even if nothing is in it
    call sb_begin
1:  cmp r12, r13
    jae 7f
    movzx edi, byte ptr [r12]
    inc r12
    cmp dil, '"'
    jne 2f
    xor r15d, 1
    mov ebx, 1
    jmp 1b
2:  cmp dil, 92
    jne 3f
    cmp r12, r13
    jae 1b
    movzx edi, byte ptr [r12]
    inc r12
    mov ebx, 1
    call sb_char
    jmp 1b
3:  test r15d, r15d
    jnz 5f
    cmp dil, 32
    je 4f
    lea eax, [rdi-9]
    cmp eax, 5
    jae 5f
4:  test ebx, ebx
    jz 1b
    call 8f
    call sb_begin
    xor ebx, ebx
    jmp 1b
5:  mov ebx, 1
    call sb_char
    jmp 1b
7:  call 8f
    done
8:  # ends a word
    sub rsp, 8
    call sb_end
    test ebx, ebx
    jz 82f
    cmp rdx, 2
    jne 81f
    cmp byte ptr [rax], '%'
    je 82f
81: inv vec_push_str, r14, rax
82: add rsp, 8
    ret

# rdi: list of words of a command → rax: percent if the first four give it a scale (`…/app-manager/scaled 100 app --`), else 0.
# edx: 0 for the application, 1 for the whole screen
fn scale_lead
    cmp qword ptr [rdi+VEC_LEN], 4
    jb 9f
    mov rbx, [rdi+VEC_AT]
    inv is_script, [rbx], [rbx+8]
    jno 9f
    if_is [rbx+48], [rbx+56], "--", 1f
    jmp 9f
1:  inv parse_num, [rbx+16], [rbx+24]
    jno 9f
    cmp rax, 100
    jb 9f
    cmp rax, 400
    ja 9f
    mov r12, rax
    xor r13d, r13d
    if_is [rbx+32], [rbx+40], "app", 2f
    mov r13d, 1
    if_is [rbx+32], [rbx+40], "screen", 2f
9:  no
2:  mov rax, r12
    mov rdx, r13
    done
# rdi, rsi: a path → yes if it is the script that leads a command with a scale, of this App Manager or the other one
fn is_script
    mov r12, rdi
    mov r13, rsi
    if_is r12, r13, "app-manager/scaled", 1f
    if_ends r12, r13, "/app-manager/scaled", 1f
    if_ends r12, r13, "/app-terminator/scaled", 1f
    no
1:  yes

# rdi, rsi: path, rdx, rcx: text of a launcher → rax: the launcher, or 0 when it is not an application
fn parse_launcher, 12
    .set p_cur, v2                  # cursor
    .set p_inside, v3
    .set p_kind, v4                 # it is an application
    .set p_nrank, v5
    .set p_crank, v6
    .set p_key, v8
    .set p_tag, v10
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    mov edi, LAU_BYTES
    call alloc
    mov rbx, rax
    ststr rbx+LAU_PATH, r12, r13
    inv path_stem, r12, r13
    ststr rbx+LAU_ID, rax, rdx
    mov qword ptr [rbx+LAU_VISIBLE], 1
    mov qword ptr [rbx+LAU_EXEC+VEC_EACH], 16
    lea rdi, [rbp+p_cur]
    inv cursor_init, , r14, r15
    xor eax, eax
    mov [rbp+p_inside], rax
    mov [rbp+p_kind], rax
    mov [rbp+p_nrank], rax
    mov [rbp+p_crank], rax
1:  lea rdi, [rbp+p_cur]
    call next_line
    jno 8f
    inv trim, rax, rdx
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz 1b
    cmp byte ptr [r12], '['
    jne 2f
    inv str_eq, r12, r13, "offset entry_group", 15
    mov [rbp+p_inside], rax
    jmp 1b
2:  cmp qword ptr [rbp+p_inside], 0
    je 1b
    cmp byte ptr [r12], '#'
    je 1b
    inv find_byte, r12, r13, '='
    cmp rax, -1
    je 1b
    # the key in r14, r15, the value in r12, r13
    mov r14, r12
    mov r15, rax
    lea rcx, [rax+1]
    add r12, rcx
    sub r13, rcx
    inv trim, r14, r15
    mov r14, rax
    mov r15, rdx
    mov qword ptr [rbp+p_tag], 0
    inv find_byte, r14, r15, '['
    cmp rax, -1
    je 4f
    lea rdi, [r14+rax+1]
    mov rsi, r15
    sub rsi, rax
    dec rsi
    mov r15, rax
3:  test rsi, rsi
    jz 31f
    cmp byte ptr [rdi+rsi-1], ']'
    jne 31f
    dec rsi
    jmp 3b
31: mov [rbp+p_tag], rsi
    call locale_rank
    # (most of a launcher is its name in other languages)
    test eax, eax
    jz 1b
    jmp 5f
4:  mov eax, 1
5:  mov [rbp+p_key], rax            # the rank
    inv trim, r12, r13
    inv unescape, rax, rdx
    mov r12, rax
    mov r13, rdx
    if_is r14, r15, "Name", 60f
    if_is r14, r15, "Comment", 61f
    cmp qword ptr [rbp+p_tag], 0
    jne 1b
    if_is r14, r15, "Type", 62f
    if_is r14, r15, "Icon", 63f
    if_is r14, r15, "Exec", 64f
    if_is r14, r15, "StartupWMClass", 65f
    if_is r14, r15, "Terminal", 66f
    if_is r14, r15, "X-AppManager-Original", 67f
    if_is r14, r15, "X-AppTerminator-Original", 67f
    if_is r14, r15, "X-AppManagerAsm-Original", 68f
    if_is r14, r15, "NoDisplay", 69f
    if_is r14, r15, "Hidden", 69f
    if_is r14, r15, "X-Flatpak", 70f
    if_is r14, r15, "X-SnapInstanceName", 71f
    jmp 1b
60: mov rax, [rbp+p_key]
    cmp rax, [rbp+p_nrank]
    jbe 1b
    mov [rbp+p_nrank], rax
    ststr rbx+LAU_NAME, r12, r13
    jmp 1b
61: mov rax, [rbp+p_key]
    cmp rax, [rbp+p_crank]
    jbe 1b
    mov [rbp+p_crank], rax
    ststr rbx+LAU_COMMENT, r12, r13
    jmp 1b
62: lit rdx, rcx, "Application"
    inv str_eq, r12, r13
    mov [rbp+p_kind], rax
    jmp 1b
63: ststr rbx+LAU_ICON, r12, r13
    jmp 1b
64: mov qword ptr [rbx+LAU_EXEC+VEC_LEN], 0
    lea rdx, [rbx+LAU_EXEC]
    inv split_exec, r12, r13
    lea rdi, [rbx+LAU_EXEC]
    call scale_lead
    mov [rbx+LAU_PERCENT], rax
    mov [rbx+LAU_REACH], rdx
    test rax, rax
    jz 1b
    add qword ptr [rbx+LAU_EXEC+VEC_AT], 64
    sub qword ptr [rbx+LAU_EXEC+VEC_LEN], 4
    sub qword ptr [rbx+LAU_EXEC+VEC_CAP], 4
    jmp 1b
65: ststr rbx+LAU_CLASS, r12, r13
    jmp 1b
66: lit rdx, rcx, "true"
    inv str_eq, r12, r13
    mov [rbx+LAU_TERMINAL], rax
    jmp 1b
67: mov qword ptr [rbx+LAU_FOREIGN], 1
68: ststr rbx+LAU_ORIGINAL, r12, r13
    jmp 1b
69: lit rdx, rcx, "true"
    inv str_eq, r12, r13
    jno 1b
    mov qword ptr [rbx+LAU_VISIBLE], 0
    jmp 1b
70: ststr rbx+LAU_FLATPAK, r12, r13
    jmp 1b
71: ststr rbx+LAU_SNAP, r12, r13
    jmp 1b
8:  cmp qword ptr [rbp+p_kind], 0
    je 9f
    cmp qword ptr [rbx+LAU_NAME+8], 0
    je 9f
    mov rax, rbx
    test rax, rax
    done
9:  no
.section .rodata
entry_group: .asciz "[Desktop Entry]"

# rdi, rsi: path → rax: the launcher in this file, or 0
fn read_launcher
    mov r12, rdi
    mov r13, rsi
    call read_file
    test rax, rax
    jz 1f
    mov rcx, rdx
    inv parse_launcher, r12, r13, rax
1:  test rax, rax
    done

# rdi: launcher → rax, rdx: the launcher that came with the application
leaf launcher_origin
    mov rax, [rdi+LAU_ORIGINAL]
    mov rdx, [rdi+LAU_ORIGINAL+8]
    test rdx, rdx
    jnz 1f
    mov rax, [rdi+LAU_PATH]
    mov rdx, [rdi+LAU_PATH+8]
1:  ret

# rdi: launcher → rax, rdx: the words of its command and how many, without a leading `env NAME=value …`
fn launcher_command
    mov rbx, [rdi+LAU_EXEC+VEC_AT]
    mov r12, [rdi+LAU_EXEC+VEC_LEN]
    test r12, r12
    jz 9f
    inv path_name, [rbx], [rbx+8]
    if_is rax, rdx, "env", 1f
    jmp 2f
1:  add rbx, 16
    dec r12
2:  test r12, r12
    jz 9f
    inv find_byte, [rbx], [rbx+8], '='
    cmp rax, -1
    je 9f
    mov rax, [rbx]
    cmp byte ptr [rax], '/'
    jne 1b
9:  mov rax, rbx
    mov rdx, r12
    done

# rdi: launcher → rax, rdx: the program it starts, found on disk, or 0. Links are not followed.
fn launcher_program
    call launcher_command
    test rdx, rdx
    jz 9f
    mov r12, [rax]
    mov r13, [rax+8]
    test r13, r13
    jz 9f
    cmp byte ptr [r12], '/'
    jne 1f
    inv exists, r12, r13
    jno 9f
    mov rax, r12
    mov rdx, r13
    test rax, rax
    done
1:  mov rbx, [bin_dirs+VEC_AT]
    mov r14, [bin_dirs+VEC_LEN]
2:  test r14, r14
    jz 9f
    inv join, [rbx], [rbx+8], r12, r13
    mov r15, rax
    push rdx
    push rdx
    inv is_file, rax, rdx
    pop rdx
    pop rdx
    mov rax, r15
    jyes 3f
    add rbx, 16
    dec r14
    jmp 2b
9:  no
3:  done

# rdi, rsi: folder, rdx: list: adds the launchers in it and below it, in the order of their names
fn launcher_files, 4
    mov [rbp+v3+VEC_AT], rdx
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, [rdx+VEC_LEN]
    inv walk_launchers, r12, r13, r14, 0
    mov rax, r15
    shl rax, 4
    add rax, [r14+VEC_AT]
    mov rsi, [r14+VEC_LEN]
    sub rsi, r15
    inv sort, rax, , 16, "offset cmp_paths"
    done
fn walk_launchers, 2
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov [rbp+v0], rcx
    call read_dir
    mov rbx, [rax+VEC_AT]
    mov r15, [rax+VEC_LEN]
1:  test r15, r15
    jz 9f
    cmp qword ptr [rbx+8], 8
    jbe 2f
    if_ends [rbx], [rbx+8], ".desktop", 3f
2:  cmp qword ptr [rbp+v0], 2
    jae 4f
    inv entry_is_dir, r12, r13, rbx
    jno 4f
    inv join, r12, r13, [rbx], [rbx+8]
    mov rcx, [rbp+v0]
    inc rcx
    inv walk_launchers, rax, rdx, r14
    jmp 4f
3:  inv join, r12, r13, [rbx], [rbx+8]
    inv vec_push_str, r14, rax
4:  add rbx, 24
    dec r15
    jmp 1b
9:  done
# Compares two paths folder by folder: `a/b` comes before `a-b`.
leaf cmp_paths
    mov rcx, [rsi+8]
    mov rdx, [rsi]
    mov rsi, [rdi+8]
    mov rdi, [rdi]
    mov r8, rsi
    cmp r8, rcx
    cmova r8, rcx
1:  test r8, r8
    jz 2f
    movzx eax, byte ptr [rdi]
    movzx r9d, byte ptr [rdx]
    cmp eax, r9d
    jne 3f
    inc rdi
    inc rdx
    dec r8
    jmp 1b
3:  cmp al, '/'
    jne 4f
    xor eax, eax
4:  cmp r9b, '/'
    jne 5f
    xor r9d, r9d
5:  sub eax, r9d
    ret
2:  xor eax, eax
    cmp rsi, rcx
    seta al
    setb cl
    movzx ecx, cl
    sub eax, ecx
    ret
