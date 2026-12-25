# Reads JSON into a tree.
.include "macros.inc"

.set J_KIND, 0                      # 1 object, 2 array, 3 string, 4 anything else as it is written
.set J_KEY, 8
.set J_TEXT, 24
.set J_FIRST, 40
.set J_NEXT, 48
.set J_BYTES, 56

.section .bss
.balign 8
j_at: .skip 8
j_end: .skip 8

# rdi, rsi: text → rax: its value, or 0 if it is no JSON
fn json_parse
    mov [j_at], rdi
    add rdi, rsi
    mov [j_end], rdi
    xor edi, edi
    call json_value
    test rax, rax
    done

# → al: the next byte that is no white space, still to be read; 0 at the end
leaf json_peek
    mov rcx, [j_at]
1:  cmp rcx, [j_end]
    jae 3f
    movzx eax, byte ptr [rcx]
    cmp al, 32
    ja 2f
    inc rcx
    jmp 1b
3:  xor eax, eax
2:  mov [j_at], rcx
    ret

# edi: how deep it is → rax: a value, or 0
fn json_value, 2
    mov [rbp+v0], rdi
    cmp edi, 60
    ja 9f
    mov edi, J_BYTES
    call alloc
    mov rbx, rax
    lea r12, [rbx+J_FIRST]          # where the next child goes
    call json_peek
    cmp al, '{'
    je 1f
    cmp al, '['
    je 2f
    cmp al, '"'
    je 5f
    # a number, true, false or null
    mov rcx, [j_at]
    mov rdx, rcx
3:  cmp rcx, [j_end]
    jae 4f
    movzx eax, byte ptr [rcx]
    cmp al, ','
    je 4f
    cmp al, '}'
    je 4f
    cmp al, ']'
    je 4f
    cmp al, 32
    jbe 4f
    inc rcx
    jmp 3b
4:  mov [j_at], rcx
    sub rcx, rdx
    jz 9f
    mov qword ptr [rbx+J_KIND], 4
    ststr rbx+J_TEXT, rdx, rcx
    jmp 8f
5:  call json_text
    jz 9f
    mov qword ptr [rbx+J_KIND], 3
    ststr rbx+J_TEXT, rax, rdx
    jmp 8f
1:  mov qword ptr [rbx+J_KIND], 1
    mov r13d, '}'
    jmp 21f
2:  mov qword ptr [rbx+J_KIND], 2
    mov r13d, ']'
21: inc qword ptr [j_at]
    call json_peek
    cmp al, r13b
    je 7f
6:  cmp qword ptr [rbx+J_KIND], 1
    jne 61f
    call json_peek
    cmp al, '"'
    jne 9f
    call json_text
    jz 9f
    mov r14, rax
    mov r15, rdx
    call json_peek
    cmp al, ':'
    jne 9f
    inc qword ptr [j_at]
61: mov rdi, [rbp+v0]
    inc rdi
    call json_value
    jz 9f
    ststr rax+J_KEY, r14, r15
    mov [r12], rax
    lea r12, [rax+J_NEXT]
    call json_peek
    cmp al, r13b
    je 7f
    cmp al, ','
    jne 9f
    inc qword ptr [j_at]
    jmp 6b
7:  inc qword ptr [j_at]
8:  mov rax, rbx
    test rax, rax
    done
9:  no

# → rax, rdx: a string, read from its first quote to behind its last one; or 0
fn json_text
    mov rbx, [j_at]
    inc rbx
    mov r12, rbx
    # most have nothing special in them
1:  cmp rbx, [j_end]
    jae 9f
    movzx eax, byte ptr [rbx]
    cmp al, '"'
    je 2f
    cmp al, 92
    je 3f
    inc rbx
    jmp 1b
2:  lea rcx, [rbx+1]
    mov [j_at], rcx
    mov rax, r12
    mov rdx, rbx
    sub rdx, r12
    test rax, rax
    done
3:  call sb_begin
    mov rbx, r12
4:  cmp rbx, [j_end]
    jae 8f
    movzx edi, byte ptr [rbx]
    inc rbx
    cmp dil, '"'
    je 7f
    cmp dil, 92
    je 5f
    call sb_char
    jmp 4b
5:  movzx edi, byte ptr [rbx]
    inc rbx
    cmp dil, 'u'
    je 6f
    mov eax, 10
    cmp dil, 'n'
    cmove edi, eax
    mov eax, 9
    cmp dil, 't'
    cmove edi, eax
    mov eax, 13
    cmp dil, 'r'
    cmove edi, eax
    call sb_char
    jmp 4b
6:  call 10f
    mov r13d, eax
    # two halves of a large one
    lea ecx, [rax-0xd800]
    cmp ecx, 0x400
    jae 61f
    cmp word ptr [rbx], 0x755c      # \u
    jne 61f
    add rbx, 2
    call 10f
    shl r13d, 10
    lea r13d, [r13+rax-0x35fdc00]
61: mov edi, r13d
    call sb_utf8
    jmp 4b
7:  mov [j_at], rbx
    call sb_end
    test rax, rax
    done
8:  call sb_peek
9:  no
10: # four hexadecimal digits
    xor eax, eax
    mov ecx, 4
11: movzx edx, byte ptr [rbx]
    inc rbx
    cmp dl, '9'
    jbe 12f
    or edx, 32
    sub edx, 'a'-10-'0'
12: sub edx, '0'
    and edx, 15
    shl eax, 4
    or eax, edx
    dec ecx
    jnz 11b
    ret

# rdi: object, rsi, rdx: key → rax: the value, or 0
fn json_get
    test rdi, rdi
    jz 9f
    mov r12, rsi
    mov r13, rdx
    mov rbx, [rdi+J_FIRST]
1:  test rbx, rbx
    jz 9f
    inv str_eq, [rbx+J_KEY], [rbx+J_KEY+8], r12, r13
    jyes 2f
    mov rbx, [rbx+J_NEXT]
    jmp 1b
2:  mov rax, rbx
    test rax, rax
    done
9:  no
# The same → rax, rdx: its text, or an empty string
leaf json_get_text
    call json_get
    jz 1f
    cmp qword ptr [rax+J_KIND], 3
    jb 1f
    mov rdx, [rax+J_TEXT+8]
    mov rax, [rax+J_TEXT]
    ret
1:  mov eax, offset nothing
    xor edx, edx
    ret
.section .rodata
nothing: .quad 0
