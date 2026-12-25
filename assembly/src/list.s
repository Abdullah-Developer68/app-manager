# Which applications are shown, and in what order. No drawing here.
.include "macros.inc"
.include "ui.inc"

.section .bss
.balign 8
.globl apps, rows, row_count, filter, sort_column, sort_reversed, parts, part_rows, part_count
apps: .skip 8                       # list of all applications, 0 until they are known
.set MOST, 8192
rows: .skip 8*MOST                  # those that are shown
row_count: .skip 8
filter: .skip 8
sort_column: .skip 8                # 0 name, 1 source, 2 size, 3 changed
sort_reversed: .skip 8
parts: .skip 8                      # list of offers that belong to no application
part_rows: .skip 8*MOST
part_count: .skip 8
.balign 8
words: .skip 16*32                  # of the search, in lower case
word_count: .skip 8

strs filter_titles, "All apps", "Updates", "Debian", "Flatpak", "Snap", "AppImage", "Installed by hand", "Command line", "Display scale"

# rdi: application, esi: filter → yes if it belongs there
leaf filter_holds
    cmp esi, F_CLI
    jae 2f
    cmp esi, F_FROM
    jae 1f
    cmp esi, F_UPDATES
    je 11f
    mov eax, 1
    jmp 9f
11: mov rax, [rdi+APP_UPDATE]
    jmp 9f
1:  sub esi, F_FROM
    xor eax, eax
    cmp [rdi+APP_SOURCE], rsi
    sete al
    jmp 9f
2:  mov rax, [rdi+APP_CLI]
    je 9f
    mov rax, [rdi+APP_PERCENT]
9:  test rax, rax
    ret
# edi: filter → rax: how many applications there are
fn filter_count
    mov r12d, edi
    xor r13d, r13d
    mov rax, [apps]
    test rax, rax
    jz 9f
    mov rbx, [rax+VEC_AT]
    mov r14, [rax+VEC_LEN]
1:  test r14, r14
    jz 9f
    mov rdi, [rbx]
    mov esi, r12d
    call filter_holds
    jz 2f
    inc r13
2:  add rbx, 8
    dec r14
    jmp 1b
9:  mov rax, r13
    done

# Brings `rows` in line with the applications, the filter and what is searched for
fn update_rows, 6
    call heap_mark
    mov [rbp+v0], rax
    mov qword ptr [row_count], 0
    mov qword ptr [part_count], 0
    # the words
    mov qword ptr [word_count], 0
    mov rsi, [query_len]
    mov edi, offset query
    call lower
    lea rdi, [rbp+v3]
    inv cursor_init, , rax, rdx
1:  lea rdi, [rbp+v3]
    call next_word
    jno 2f
    mov rcx, [word_count]
    cmp ecx, 32
    jae 2f
    shl ecx, 4
    ststr words+rcx, rax, rdx
    inc qword ptr [word_count]
    jmp 1b
2:  mov rax, [apps]
    test rax, rax
    jz 9f
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
3:  test r12, r12
    jz 4f
    mov r13, [rbx]
    add rbx, 8
    dec r12
    mov rdi, r13
    mov esi, [filter]
    call filter_holds
    jz 3b
    inv rank, r13
    cmp eax, -1
    je 3b
    mov [r13+APP_RANK], rax
    mov rcx, [row_count]
    cmp rcx, MOST
    jae 4f
    mov [rows+rcx*8], r13
    inc qword ptr [row_count]
    jmp 3b
4:  # the applications come sorted by name, and these sorts keep that order among equals
    mov rax, [sort_column]
    test eax, eax
    jz 5f
    mov rcx, [orders+rax*8]
    inv sort, "offset rows", [row_count], 8
5:  cmp qword ptr [sort_reversed], 0
    je 6f
    mov edi, offset rows
    mov rax, [row_count]
    lea rsi, [rows+rax*8-8]
51: cmp rdi, rsi
    jae 6f
    mov rax, [rdi]
    mov rcx, [rsi]
    mov [rdi], rcx
    mov [rsi], rax
    add rdi, 8
    sub rsi, 8
    jmp 51b
6:  cmp qword ptr [word_count], 0
    je 7f
    cmp qword ptr [sort_column], 0
    jne 7f
    inv sort, "offset rows", [row_count], 8, "offset by_rank"
7:  # what belongs to no application, with all the words in its name
    mov rax, [parts]
    test rax, rax
    jz 9f
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
8:  test r12, r12
    jz 9f
    mov rax, [rbx]
    inv lower, [rax+OFF_NAME], [rax+OFF_NAME+8]
    mov r13, rax
    mov r14, rdx
    xor r15d, r15d
81: cmp r15, [word_count]
    jae 82f
    mov eax, r15d
    shl eax, 4
    inv str_has, r13, r14, [words+rax], [words+rax+8]
    jz 83f
    inc r15
    jmp 81b
82: mov rcx, [part_count]
    mov rax, [rbx]
    mov [part_rows+rcx*8], rax
    inc qword ptr [part_count]
83: add rbx, 8
    dec r12
    jmp 8b
9:  mov rdi, [rbp+v0]
    call heap_release
    done
.section .rodata
.balign 8
orders: .quad 0, by_source, by_size, by_changed
leaf by_source
    mov rax, [rdi]
    mov rcx, [rsi]
    mov rax, [rax+APP_SOURCE]
    sub rax, [rcx+APP_SOURCE]
    ret
leaf by_size                        # the largest first
    mov rcx, [rdi]
    mov rdx, [rsi]
    mov rax, [rdx+APP_SIZE]
    cmp rax, [rcx+APP_SIZE]
    jmp by_flags
leaf by_changed
    mov rcx, [rdi]
    mov rdx, [rsi]
    mov rax, [rdx+APP_CHANGED]
    cmp rax, [rcx+APP_CHANGED]
    jmp by_flags
leaf by_flags
    mov eax, 0
    je 1f
    mov eax, 1
    mov ecx, -1
    cmovl eax, ecx
1:  ret
leaf by_rank
    mov rax, [rdi]
    mov rcx, [rsi]
    mov rax, [rax+APP_RANK]
    sub rax, [rcx+APP_RANK]
    ret

# How well an application answers the search. rdi: application → eax: 0 best, -1 not at all. Every word has to be somewhere.
fn rank, 10
    mov rbx, rdi
    xor r12d, r12d                  # the worst so far
    xor r13d, r13d                  # word
    cmp qword ptr [word_count], 0
    je 9f
    inv app_identifier, rbx
    inv lower, rax, rdx
    ststr rbp+v1, rax, rdx
    inv lower, [rbx+APP_SUMMARY], [rbx+APP_SUMMARY+8]
    ststr rbp+v3, rax, rdx
    inv normal, [rbx+APP_LOWER], [rbx+APP_LOWER+8]
    ststr rbp+v5, rax, rdx
1:  cmp r13, [word_count]
    jae 9f
    mov eax, r13d
    shl eax, 4
    ldstr r14, r15, words+rax
    inc r13
    inv str_starts, [rbx+APP_LOWER], [rbx+APP_LOWER+8], r14, r15
    jnz 1b
    mov ecx, 1
    mov [rbp+v6], rcx
    inv str_has, [rbx+APP_LOWER], [rbx+APP_LOWER+8], r14, r15
    jnz 5f
    inv normal, r14, r15
    cmp rdx, 2
    jbe 2f
    mov r8, rax
    mov r9, rdx
    inv str_has, [rbp+v5], [rbp+v5+8], r8, r9
    jnz 5f
2:  mov qword ptr [rbp+v6], 2
    inv str_has, [rbp+v1], [rbp+v1+8], r14, r15
    jnz 5f
    mov qword ptr [rbp+v6], 3
    inv str_has, [rbp+v3], [rbp+v3+8], r14, r15
    jnz 5f
    mov eax, -1
    done
5:  mov rax, [rbp+v6]
    cmp r12, rax
    cmovb r12, rax
    jmp 1b
9:  mov rax, r12
    done

# rdi: when, in seconds since 1970, or -1: adds `3 d ago` to the text begun, and a plain date after a month
fn sb_when
    mov r12, rdi
    cmp r12, -1
    jne 1f
    say_ "Unknown"
    done
1:  call now
    sub rax, r12
    mov ecx, 0
    cmovl rax, rcx
    cmp rax, 60
    jae 2f
    say_ "Just now"
    done
2:  mov rcx, 60
    lit r14, r15, " min ago"
    cmp rax, 3600
    jb 3f
    mov rcx, 3600
    lit r14, r15, " h ago"
    cmp rax, 86400
    jb 3f
    mov rcx, 86400
    lit r14, r15, " d ago"
    cmp rax, 2592000
    jae 4f
3:  xor edx, edx
    div rcx
    inv sb_num, rax
    inv sb_str, r14, r15
    done
4:  # Howard Hinnant's calendar
    mov rax, r12
    xor edx, edx
    mov ecx, 86400
    div rcx
    add rax, 719468
    xor edx, edx
    mov ecx, 146097
    div rcx
    mov rbx, rax                    # era
    mov r12, rdx                    # day of it
    mov rax, r12
    xor edx, edx
    mov ecx, 1460
    div rcx
    mov r13, r12
    sub r13, rax
    mov rax, r12
    xor edx, edx
    mov ecx, 36524
    div rcx
    add r13, rax
    mov rax, r12
    xor edx, edx
    mov ecx, 146096
    div rcx
    sub r13, rax
    mov rax, r13
    xor edx, edx
    mov ecx, 365
    div rcx
    mov r13, rax                    # year of the era
    imul rcx, rax, 365
    sub r12, rcx
    mov rcx, r13
    shr rcx, 2
    sub r12, rcx
    mov rax, r13
    xor edx, edx
    mov ecx, 100
    div rcx
    add r12, rax                    # day of the year, from March on
    lea rax, [r12+r12*4+2]
    xor edx, edx
    mov ecx, 153
    div rcx
    mov r14, rax                    # month, from March on
    imul rax, rax, 153
    add rax, 2
    xor edx, edx
    mov ecx, 5
    div rcx
    sub r12, rax
    inc r12                         # day
    imul rbx, rbx, 400
    add rbx, r13
    lea rax, [r14+3]
    cmp r14, 10
    jb 5f
    lea rax, [r14-9]
    inc rbx
5:  mov r14, rax
    inv sb_num, r12
    mov dil, 32
    call sb_char
    lea rdi, [r14+r14*2]
    lea rdi, [months+rdi-3]
    mov esi, 3
    call sb_str
    mov dil, 32
    call sb_char
    inv sb_num, rbx
    done
.section .rodata
months: .ascii "JanFebMarAprMayJunJulAugSepOctNovDec"

# Finds an application by its key. rdi, rsi: key → rax: it, or 0
fn app_by_key
    mov r12, rdi
    mov r13, rsi
    mov rax, [apps]
    test rax, rax
    jz 9f
    mov rbx, [rax+VEC_AT]
    mov r14, [rax+VEC_LEN]
1:  test r14, r14
    jz 9f
    mov r15, [rbx]
    inv str_eq, [r15+APP_KEY], [r15+APP_KEY+8], r12, r13
    jyes 2f
    add rbx, 8
    dec r14
    jmp 1b
2:  mov rax, r15
    test rax, rax
    done
9:  no
