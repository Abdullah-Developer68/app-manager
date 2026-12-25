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
fonts_state: .skip 16               # which fonts there are, for what is kept
.set OTHERS, 9                      # fonts for letters the first ones do not have (FONTS less three)
.set NOBODY, 64
nobody: .skip 4*NOBODY              # letters that no font has
nobody_count: .skip 8
others_read: .skip 8
others_text: .skip 16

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
    ststr fonts_state, rax, rdx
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
    jyes 2f
    call fonts_any
    mov r15, rax
    mov r14, rdx
    inv fonts_open, r15, r14
    jno 8f
2:  inv kept_write, "offset fonts_name", rbx, [rbp+v0], [rbp+v1], r15, r14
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
    arg_lit "%{weight}:%{index} %{file}\n"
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
    inv find_byte, r14, r15, ':'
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
7:  # no such family as a file we can read
    call fonts_any
    done
# What the desktop takes for sans-serif → rax, rdx: a line for fonts_open
fn fonts_any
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

# ---- letters that those fonts do not have ----
# Looks for fonts for those that came up → yes if one was found: everything should be written again
fn fonts_more, 4
    mov qword ptr [fonts_wanted], 0
    mov qword ptr [rbp+v0], 0       # whether one was found
    cmp qword ptr [others_read], 0
    jne 2f
    # what was found out before: `+` and a font, or `-` and a letter
    mov qword ptr [others_read], 1
    lit r8, r9, "fonts-other"
    inv kept_read, r8, r9, [fonts_state], [fonts_state+8]
    test rax, rax
    jz 2f
    ststr others_text, rax, rdx
    lea rdi, [rbp+v3]
    inv cursor_init, , rax, rdx
1:  lea rdi, [rbp+v3]
    call next_line
    jno 2f
    cmp rdx, 3
    jb 1b
    lea rdi, [rax+2]
    lea rsi, [rdx-2]
    cmp byte ptr [rax], '+'
    je 11f
    call parse_num
    jno 1b
    inv nobody_add, rax
    jmp 1b
11: call other_open
    jno 1b
    inc qword ptr [fallbacks]
    jmp 1b
2:  xor r12d, r12d
    mov r15, [nobody_count]
    mov r14, [fallbacks]
3:  cmp r12, [missing_count]
    jae 7f
    mov ebx, [missing+r12*4]
    inc r12d
    xor eax, eax
4:  cmp rax, [nobody_count]
    jae 5f
    cmp [nobody+rax*4], ebx
    je 3b
    inc eax
    jmp 4b
5:  inv fallback_for, rbx
    test eax, eax
    js 6f
    mov qword ptr [rbp+v0], 1
    jmp 3b
6:  call other_ask
    jyes 61f
    inv nobody_add, rbx
    jmp 3b
61: mov qword ptr [rbp+v0], 1
    jmp 3b
7:  # what is new is kept
    mov qword ptr [fonts_wanted], 0
    cmp r15, [nobody_count]
    jne 8f
    cmp r14, [fallbacks]
    je 9f
8:  call sb_begin
    inv sb_str, [others_text], [others_text+8]
81: cmp r15, [nobody_count]
    jae 82f
    say_ "- "
    mov edi, [nobody+r15*4]
    call sb_num
    mov dil, 10
    call sb_char
    inc r15d
    jmp 81b
82: call sb_end
    ststr others_text, rax, rdx
    mov r12, rax
    mov r13, rdx
    lit rdi, rsi, "fonts-other"
    inv kept_write, , , [fonts_state], [fonts_state+8], r12, r13
9:  cmp qword ptr [rbp+v0], 0
    done
leaf nobody_add
    mov rax, [nobody_count]
    cmp rax, NOBODY
    jae 1f
    mov [nobody+rax*4], edi
    inc qword ptr [nobody_count]
1:  ret
# rdi, rsi: `index file` → yes if it could be opened, behind those that are there
fn other_open
    mov r12, rdi
    mov r13, rsi
    mov rbx, [fallbacks]
    cmp rbx, OTHERS
    jae 9f
    inv find_byte, r12, r13, 32
    cmp rax, -1
    je 9f
    mov r14, rax
    inv parse_num, r12, r14
    jno 9f
    mov edx, eax
    lea rdi, [r12+r14+1]
    mov rsi, r13
    sub rsi, r14
    dec rsi
    lea ecx, [rbx+3]
    shl ecx, 7
    add ecx, offset fonts
    call font_open
    done
9:  no
# ebx: a letter → yes if a font was found that has it
fn other_ask
    cmp qword ptr [fallbacks], OTHERS
    jae 9f
    call sb_begin
    say_ "sans:charset="
    mov edi, ebx
    call sb_hex
    say_ ":fontformat=TrueType:color=False"
    call sb_end
    mov r12, rax
    mov r13, rdx
    call argv_begin
    arg_lit "fc-match"
    arg_lit "-f"
    arg_lit "%{index} %{file}"
    arg_str r12, r13
    call argv_end
    inv proc_run, rax, P_CLANG
    mov r14, rax
    cmp qword ptr [r14+PROC_STATUS], 0
    jne 9f
    inv other_open, [r14+PROC_OUT], [r14+PROC_OUT+8]
    jno 9f
    # (it names the nearest one if there is none)
    mov eax, [fallbacks]
    lea edi, [rax+3]
    shl edi, 7
    add edi, offset fonts
    mov esi, ebx
    call glyph_of
    test eax, eax
    jz 9f
    inc qword ptr [fallbacks]
    call sb_begin
    inv sb_str, [others_text], [others_text+8]
    say_ "+ "
    inv sb_str, [r14+PROC_OUT], [r14+PROC_OUT+8]
    mov dil, 10
    call sb_char
    call sb_end
    ststr others_text, rax, rdx
    yes
9:  no
