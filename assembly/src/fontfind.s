# Which files the letters come from: asks fontconfig (`fc-list`, `fc-match`), and remembers the answer until fonts are installed.
.include "macros.inc"

.section .rodata
fonts_name: .ascii "fonts-bold"     # (without its end for the window)
.balign 4
wanted: .long 80, 100, 180, 200     # regular, medium and semibold, as fontconfig counts them; bold instead of semibold for title bars
.section .bss
.balign 8
.globl fonts_bold
fonts_bold: .skip 8                 # title bars it is

# rdi, rsi: the family → yes if there are letters to write with
fn fonts_load, 4
    mov r12, rdi
    mov r13, rsi
    call state_begin
    inv sb_str, r12, r13
    lit rdi, rsi, "/usr/share/fonts"
    call state_file
    lit rdi, rsi, "/usr/local/share/fonts"
    call state_file
    lit rdi, rsi, "/var/cache/fontconfig"
    call state_file
    lit rdi, rsi, "/etc/fonts"
    call state_file
    lit rdx, rcx, "fonts"
    inv join, [data], [data+8]
    inv state_file, rax, rdx
    lit rdx, rcx, ".fonts"
    inv join, [home], [home+8]
    inv state_file, rax, rdx
    call sb_end
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    mov r8, rax
    mov r9, rdx
    mov ebx, 5
    mov eax, 10
    cmp qword ptr [fonts_bold], 0
    cmovne ebx, eax
    inv kept_read, "offset fonts_name", rbx, r8, r9
    test rax, rax
    jz 1f
    inv fonts_open, rax, rdx
    jyes 9f
1:  inv fonts_ask, r12, r13
    mov r15, rax
    mov r14, rdx
    inv fonts_open, r15, r14
    jno 8f
    inv kept_write, "offset fonts_name", rbx, [rbp+v0], [rbp+v1], r15, r14
9:  yes
8:  no

# rdi, rsi: three lines, each `index file` → yes if the first could be opened. A line that is like an earlier one uses its font.
fn fonts_open, 6
    lea r8, [rbp+v3]
    mov rdx, rsi
    mov rsi, rdi
    mov rdi, r8
    call cursor_init
    xor r12d, r12d
1:  cmp r12d, 3
    jae 8f
    lea rdi, [rbp+v3]
    call next_line
    jno 7f
    mov rbx, rax
    mov r13, rdx
    inv find_byte, rbx, r13, 32
    cmp rax, -1
    je 7f
    mov r14, rax
    inv parse_num, rbx, r14
    mov r15, rax
    lea rdi, [rbx+r14+1]
    mov rsi, r13
    sub rsi, r14
    dec rsi
    imul ecx, r12d, 128
    add ecx, offset fonts
    mov edx, r15d
    call font_open
    jno 7f
    inc r12d
    jmp 1b
7:  # the rest looks like the regular one
    test r12d, r12d
    jz 9f
71: cmp r12d, 3
    jae 8f
    imul edi, r12d, 128
    add edi, offset fonts
    mov esi, offset fonts
    mov ecx, 128
    rep movsb
    inc r12d
    jmp 71b
8:  yes
9:  no

# rdi, rsi: family → rax, rdx: three lines for fonts_open
fn fonts_ask, 12
    mov r12, rdi
    mov r13, rsi
    call argv_begin
    arg_lit "fc-list"
    arg_lit "-f"
    arg_lit "%{weight} %{index} %{file}\n"
    call sb_begin
    # (what has a meaning in a pattern gets a backslash)
    xor ebx, ebx
1:  cmp rbx, r13
    jae 2f
    mov r14b, [r12+rbx]
    cmp r14b, '-'
    je 11f
    cmp r14b, ':'
    je 11f
    cmp r14b, ','
    jne 12f
11: mov dil, 92
    call sb_char
12: mov dil, r14b
    call sb_char
    inc rbx
    jmp 1b
2:  say_ ":slant=0:fontformat=TrueType"
    call sb_end
    inv argv_add, rax, rdx
    call argv_end
    inv proc_run, rax, P_CLANG
    mov rbx, rax
    cmp qword ptr [rbx+PROC_STATUS], 0
    jne 7f
    # for each of the three the nearest weight
    call sb_begin
    mov dword ptr [rbp+v11], 0
3:  mov eax, [rbp+v11]
    cmp eax, 3
    jae 6f
    cmp eax, 2
    jb 31f
    add eax, [fonts_bold]
31: mov r12d, [wanted+rax*4]
    mov r13d, 0x7fffffff            # how far off
    lea rdi, [rbp+v3]
    inv cursor_init, , [rbx+PROC_OUT], [rbx+PROC_OUT+8]
4:  lea rdi, [rbp+v3]
    call next_line
    jno 5f
    mov r14, rax
    mov r15, rdx
    inv find_byte, r14, r15, 32
    cmp rax, -1
    je 4b
    mov [rbp+v4], rax
    inv parse_num, r14, rax
    jyes 41f
    mov eax, 80                     # (one file with all weights)
41: sub eax, r12d
    mov ecx, eax
    neg ecx
    cmovns eax, ecx
    cmp eax, r13d
    jae 4b
    mov r13d, eax
    mov rcx, [rbp+v4]
    lea rax, [r14+rcx+1]
    sub r15, rcx
    dec r15
    ststr rbp+v6, rax, r15
    jmp 4b
5:  cmp r13d, 0x7fffffff
    je 65f
    inv sb_str, [rbp+v6], [rbp+v6+8]
    mov dil, 10
    call sb_char
    inc dword ptr [rbp+v11]
    jmp 3b
65: call sb_end
    jmp 7f
6:  call sb_end
    done
7:  # no such family as a file we can read: what the desktop would take for sans-serif
    call argv_begin
    arg_lit "fc-match"
    arg_lit "-f"
    arg_lit "%{index} %{file}\n"
    arg_lit "sans:slant=0:fontformat=TrueType"
    call argv_end
    inv proc_run, rax, P_CLANG
    mov rdx, [rax+PROC_OUT+8]
    mov rax, [rax+PROC_OUT]
    done
