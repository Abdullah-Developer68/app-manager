# Asking services of the desktop through `gdbus`, and reading what they answer: the text form of GVariant, such as
# `(uint32 5, [('eDP-1', 1.25)], {'is-current': <true>})`.
.include "macros.inc"

.section .bss
.balign 8
v_at: .skip 8
v_end: .skip 8

# rdi, rsi: text → rax: its value, or 0
fn gv_parse
    mov [v_at], rdi
    add rsi, rdi
    mov [v_end], rsi
    xor edi, edi
    call gv_value
    done

# → al: the next byte that is no white space, still to be read; 0 at the end
leaf gv_peek
1:  mov rcx, [v_at]
    xor eax, eax
    cmp rcx, [v_end]
    jae 2f
    movzx eax, byte ptr [rcx]
    cmp al, 32
    je 3f
    cmp al, 10
    je 3f
2:  ret
3:  inc qword ptr [v_at]
    jmp 1b

# edi: how deep it is → rax: a value, or 0
fn gv_value, 2
    cmp edi, 40
    ja 9f
    mov [rbp+v0], rdi
    mov edi, GV_BYTES
    call alloc
    mov rbx, rax
    mov qword ptr [rbx+GV_ITEMS+VEC_EACH], 8
1:  call gv_peek
    mov rcx, [v_at]
    cmp al, '<'
    je 2f
    cmp al, '('
    je 3f
    cmp al, '['
    je 3f
    cmp al, '{'
    je 3f
    cmp al, 39
    je 5f
    cmp al, '"'
    je 5f
    cmp al, '@'
    je 6f
    cmp al, '-'
    je 7f
    lea edx, [rax-'0']
    cmp edx, 10
    jb 7f
    lea edx, [rax-'a']
    cmp edx, 26
    jb 6f
    jmp 9f
2:  # a value of any type: what is in it counts
    inc qword ptr [v_at]
    mov rdi, [rbp+v0]
    inc edi
    call gv_value
    test rax, rax
    jz 9f
    mov rbx, rax
    call gv_peek
    cmp al, '>'
    jne 9f
    inc qword ptr [v_at]
    jmp 99f
3:  mov [rbx+GV_KIND], rax
    inc qword ptr [v_at]
    mov r12d, ')'
    mov ecx, ']'
    cmp al, '['
    cmove r12d, ecx
    mov ecx, '}'
    cmp al, '{'
    cmove r12d, ecx
4:  call gv_peek
    inc qword ptr [v_at]
    cmp al, r12b
    je 99f
    cmp al, ','
    je 4b
    cmp al, ':'
    je 4b
    test al, al
    jz 9f
    dec qword ptr [v_at]
    mov rdi, [rbp+v0]
    inc edi
    call gv_value
    test rax, rax
    jz 9f
    lea rdi, [rbx+GV_ITEMS]
    mov rsi, rax
    call vec_push_q
    jmp 4b
5:  # a text
    mov r12d, eax
    mov byte ptr [rbx+GV_KIND], 39
    inc qword ptr [v_at]
    call sb_begin
51: mov rcx, [v_at]
    cmp rcx, [v_end]
    jae 9f
    movzx edi, byte ptr [rcx]
    inc qword ptr [v_at]
    cmp dil, r12b
    je 54f
    cmp dil, 92
    jne 53f
    movzx edi, byte ptr [rcx+1]
    inc qword ptr [v_at]
    cmp dil, 'n'
    jne 53f
    mov dil, 10
53: call sb_char
    jmp 51b
54: call sb_end
    ststr rbx+GV_TEXT, rax, rdx
    jmp 99f
6:  # a word: true, false, or the type of what follows
    mov r12, rcx
61: inc rcx
    cmp rcx, [v_end]
    jae 62f
    movzx eax, byte ptr [rcx]
    cmp al, 32
    je 62f
    cmp al, ','
    je 62f
    cmp al, '>'
    je 62f
    cmp al, ')'
    je 63f
    cmp al, ']'
    je 62f
    cmp al, '}'
    je 63f
    jmp 61b
63: # (these also belong to a type: `@a{sv} {}`, `@(uu) (1, 2)`)
    cmp byte ptr [r12], '@'
    je 61b
62: mov [v_at], rcx
    mov r13, rcx
    sub r13, r12
    if_is r12, r13, "true", 64f
    if_is r12, r13, "false", 65f
    jmp 1b
64: mov byte ptr [rbx+GV_KIND], 't'
    jmp 99f
65: mov byte ptr [rbx+GV_KIND], 'f'
    jmp 99f
7:  # a number
    mov byte ptr [rbx+GV_KIND], '1'
    mov r12, rcx
71: inc rcx
    cmp rcx, [v_end]
    jae 72f
    movzx eax, byte ptr [rcx]
    cmp al, '.'
    je 71b
    cmp al, 'e'
    je 71b
    cmp al, '-'
    je 71b
    cmp al, '+'
    je 71b
    sub eax, '0'
    cmp eax, 10
    jb 71b
72: mov [v_at], rcx
    mov rdx, rcx
    sub rdx, r12
    ststr rbx+GV_TEXT, r12, rdx
    inv gv_number, r12, rdx
    movsd [rbx+GV_NUM], xmm0
99: mov rax, rbx
    test rax, rax
    done
9:  no

# rdi, rsi: `-1.5e-07` → xmm0
fn gv_number
    mov r12, rdi
    mov r13, rsi
    xor r14d, r14d
    cmp byte ptr [r12], '-'
    jne 1f
    inc r14d
    inc r12
    dec r13
1:  xor ebx, ebx                    # its exponent
    inv find_byte, r12, r13, 'e'
    cmp rax, -1
    je 2f
    lea rdi, [r12+rax+1]
    mov rsi, r13
    sub rsi, rax
    dec rsi
    mov r13, rax
    xor r15d, r15d
    cmp byte ptr [rdi], '-'
    sete r15b
    je 11f
    cmp byte ptr [rdi], '+'
    jne 12f
11: inc rdi
    dec rsi
12: call parse_num
    mov ebx, eax
    test r15d, r15d
    jz 2f
    neg ebx
2:  inv parse_decimal, r12, r13
    movsd xmm1, [ten]
3:  test ebx, ebx
    jz 5f
    js 4f
    mulsd xmm0, xmm1
    dec ebx
    jmp 3b
4:  divsd xmm0, xmm1
    inc ebx
    jmp 3b
5:  test r14d, r14d
    jz 6f
    xorpd xmm0, [only_sign]
6:  done
.section .rodata
.balign 16
.globl only_sign
only_sign: .quad 0x8000000000000000, 0
ten: .double 10

# rdi: value, rsi: which part → rax: it, or 0
leaf gv_item
    xor eax, eax
    test rdi, rdi
    jz 1f
    cmp rsi, [rdi+GV_ITEMS+VEC_LEN]
    jae 1f
    mov rax, [rdi+GV_ITEMS+VEC_AT]
    mov rax, [rax+rsi*8]
1:  test rax, rax
    ret
# rdi: value, rsi: which part → rax: this whole number
leaf gv_int
    call gv_item
    jz 1f
    cvttsd2si rax, [rax+GV_NUM]
1:  ret
# rdi: dictionary, rsi, rdx: key → rax: its value, or 0
fn gv_get
    test rdi, rdi
    jz 9f
    mov r12, rsi
    mov r13, rdx
    mov rbx, [rdi+GV_ITEMS+VEC_AT]
    mov r14, [rdi+GV_ITEMS+VEC_LEN]
1:  cmp r14, 2
    jb 9f
    mov rax, [rbx]
    inv str_eq, [rax+GV_TEXT], [rax+GV_TEXT+8], r12, r13
    jyes 2f
    add rbx, 16
    sub r14, 2
    jmp 1b
2:  mov rax, [rbx+8]
    test rax, rax
    done
9:  no

# ---- asking ----
# rdi, rsi: service, rdx, rcx: object, r8, r9: method. What the method is told is added with argv_add; bus_ask then asks.
fn bus_begin, 6
    ststr rbp+v1, rdi, rsi
    ststr rbp+v3, rdx, rcx
    ststr rbp+v5, r8, r9
    call argv_begin
    arg_lit "gdbus"
    arg_lit "call"
    arg_lit "--session"
    arg_lit "--dest"
    arg_str [rbp+v1], [rbp+v1+8]
    arg_lit "--object-path"
    arg_str [rbp+v3], [rbp+v3+8]
    arg_lit "--method"
    arg_str [rbp+v5], [rbp+v5+8]
    done
# → rax: what it answered, or 0 with an `error`
fn bus_ask
    call argv_end
    xor esi, esi
    inv proc_run, rax
    mov rbx, rax
    cmp qword ptr [rbx+PROC_STATUS], 0
    jne 9f
    inv gv_parse, [rbx+PROC_OUT], [rbx+PROC_OUT+8]
    done
9:  inv trim, [rbx+PROC_ERR], [rbx+PROC_ERR+8]
    ststr error, rax, rdx
    no

# rdi, rsi: title, rdx, rcx: text: a notification of the desktop. Nobody sees what a program started from the menu prints.
fn notice_show
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    lit rdi, rsi, "org.freedesktop.Notifications"
    lit rdx, rcx, "/org/freedesktop/Notifications"
    lit r8, r9, "org.freedesktop.Notifications.Notify"
    call bus_begin
    arg_lit "App Manager"
    arg_lit "0"
    arg_lit "app-manager-asm"
    arg_str r12, r13
    arg_str r14, r15
    arg_lit "[]"
    arg_lit "{}"
    arg_lit "int32 -1"
    call bus_ask
    done
