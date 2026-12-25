# Strings: looking at them, taking them apart. Nothing here makes a copy unless it says so.
.include "macros.inc"

# rdi, rsi and rdx, rcx: two strings → yes if they are the same
leaf str_eq
    cmp rsi, rcx
    jne 8f
1:  cmp rcx, 8
    jb 2f
    mov rax, [rdi]
    cmp rax, [rdx]
    jne 8f
    add rdi, 8
    add rdx, 8
    sub rcx, 8
    jmp 1b
2:  test rcx, rcx
    jz 9f
    mov al, [rdi]
    cmp al, [rdx]
    jne 8f
    inc rdi
    inc rdx
    dec rcx
    jmp 2b
8:  xor eax, eax
    ret
9:  mov eax, 1
    test eax, eax
    ret

# The same without regard to the case of ASCII letters
leaf str_eq_nocase
    cmp rsi, rcx
    jne 8f
1:  test rcx, rcx
    jz 9f
    movzx eax, byte ptr [rdi]
    movzx r8d, byte ptr [rdx]
    lea r9d, [rax-'A']
    cmp r9d, 26
    jae 2f
    or eax, 32
2:  lea r9d, [r8-'A']
    cmp r9d, 26
    jae 3f
    or r8d, 32
3:  cmp eax, r8d
    jne 8f
    inc rdi
    inc rdx
    dec rcx
    jmp 1b
8:  xor eax, eax
    ret
9:  mov eax, 1
    test eax, eax
    ret

# → eax below, at or above 0: how the first compares with the second, byte by byte
leaf str_cmp
    mov r8, rsi
    cmp r8, rcx
    cmova r8, rcx
1:  test r8, r8
    jz 2f
    movzx eax, byte ptr [rdi]
    movzx r9d, byte ptr [rdx]
    sub eax, r9d
    jnz 3f
    inc rdi
    inc rdx
    dec r8
    jmp 1b
2:  xor eax, eax
    cmp rsi, rcx
    seta al
    setb cl
    movzx ecx, cl
    sub eax, ecx
3:  ret

# Whether the first begins with the second.
leaf str_starts
    cmp rsi, rcx
    jb 8f
    mov rsi, rcx
    jmp str_eq
8:  xor eax, eax
    ret
# Whether the first ends with the second.
leaf str_ends
    cmp rsi, rcx
    jb 8f
    add rdi, rsi
    sub rdi, rcx
    mov rsi, rcx
    jmp str_eq
8:  xor eax, eax
    ret

# rdi, rsi: string, dl: a byte → rax: where it is first, or -1
leaf find_byte
    xor eax, eax
    movzx edx, dl
    movd xmm1, edx
    punpcklbw xmm1, xmm1
    pshuflw xmm1, xmm1, 0
    punpcklqdq xmm1, xmm1
1:  lea rcx, [rax+16]
    cmp rcx, rsi
    ja 2f
    movdqu xmm0, [rdi+rax]
    pcmpeqb xmm0, xmm1
    pmovmskb r8d, xmm0
    test r8d, r8d
    jnz 5f
    mov rax, rcx
    jmp 1b
2:  cmp rax, rsi
    jae 4f
    cmp [rdi+rax], dl
    je 6f
    inc rax
    jmp 2b
4:  mov rax, -1
    ret
5:  bsf r8d, r8d
    add rax, r8
6:  ret
# → rax: where it is last, or -1
leaf find_last
    mov rax, rsi
1:  dec rax
    js 2f
    cmp [rdi+rax], dl
    jne 1b
    ret
2:  mov rax, -1
    ret

# rdi, rsi: string, rdx, rcx: part → rax: where the part is first, or -1
fn str_find
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    xor r15d, r15d
    test r14, r14
    jz 8f
1:  lea rdi, [rbx+r15]
    mov rsi, r12
    sub rsi, r15
    sub rsi, r14
    inc rsi
    jle 7f
    mov dl, [r13]
    call find_byte
    cmp rax, -1
    je 7f
    add r15, rax
    lea rdi, [rbx+r15]
    inv str_eq, , r14, r13, r14
    jyes 8f
    inc r15
    jmp 1b
7:  mov r15, -1
8:  mov rax, r15
    done
leaf str_has
    call str_find
    inc rax
    setnz al
    movzx eax, al
    test eax, eax
    ret

# rdi, rsi → rax, rdx: without white space around it
leaf trim
1:  test rsi, rsi
    jz 3f
    movzx eax, byte ptr [rdi]
    cmp al, 32
    je 11f
    lea ecx, [rax-9]
    cmp ecx, 5
    jae 2f
11: inc rdi
    dec rsi
    jmp 1b
2:  movzx eax, byte ptr [rdi+rsi-1]
    cmp al, 32
    je 21f
    lea ecx, [rax-9]
    cmp ecx, 5
    jae 3f
21: dec rsi
    jnz 2b
3:  mov rax, rdi
    mov rdx, rsi
    ret
leaf trim_start
1:  test rsi, rsi
    jz 3f
    movzx eax, byte ptr [rdi]
    cmp al, 32
    je 11f
    lea ecx, [rax-9]
    cmp ecx, 5
    jae 3f
11: inc rdi
    dec rsi
    jmp 1b
3:  mov rax, rdi
    mov rdx, rsi
    ret

# ---- going through a text ----
# A cursor is three quadwords: where it is, the end, and whether it is through.
# rdi: cursor, rsi, rdx: text
leaf cursor_init
    mov [rdi], rsi
    add rdx, rsi
    mov [rdi+8], rdx
    mov qword ptr [rdi+16], 0
    ret
# rdi: cursor → yes and rax, rdx: the next line without its end; no when there are none left
fn next_line
    mov rbx, rdi
    mov r12, [rbx]
    mov rsi, [rbx+8]
    sub rsi, r12
    jz 8f
    inv find_byte, r12, , 10
    cmp rax, -1
    jne 1f
    mov rdx, [rbx+8]
    mov [rbx], rdx
    sub rdx, r12
    jmp 2f
1:  lea rcx, [r12+rax+1]
    mov [rbx], rcx
    mov rdx, rax
2:  test rdx, rdx
    jz 3f
    cmp byte ptr [r12+rdx-1], 13
    jne 3f
    dec rdx
3:  mov rax, r12
    mov ecx, 1
    test ecx, ecx
    done
8:  no
# rdi: cursor, dl: a byte → yes and rax, rdx: what is before the next one of these. The last part may be empty.
fn next_part
    mov rbx, rdi
    cmp qword ptr [rbx+16], 0
    jne 8f
    mov r12, [rbx]
    mov rdi, r12
    mov rsi, [rbx+8]
    sub rsi, r12
    call find_byte
    cmp rax, -1
    jne 1f
    mov qword ptr [rbx+16], 1
    mov rdx, [rbx+8]
    sub rdx, r12
    jmp 2f
1:  lea rcx, [r12+rax+1]
    mov [rbx], rcx
    mov rdx, rax
2:  mov rax, r12
    mov ecx, 1
    test ecx, ecx
    done
8:  no
# rdi: cursor → yes and rax, rdx: the next word between white space
fn next_word
    mov rbx, rdi
    mov r12, [rbx]
    mov r13, [rbx+8]
1:  cmp r12, r13
    jae 8f
    movzx eax, byte ptr [r12]
    cmp al, 32
    je 2f
    lea ecx, [rax-9]
    cmp ecx, 5
    jae 3f
2:  inc r12
    jmp 1b
3:  mov r14, r12
4:  inc r12
    cmp r12, r13
    jae 5f
    movzx eax, byte ptr [r12]
    cmp al, 32
    je 5f
    lea ecx, [rax-9]
    cmp ecx, 5
    jae 4b
5:  mov [rbx], r12
    mov rdx, r12
    sub rdx, r14
    mov rax, r14
    mov ecx, 1
    test ecx, ecx
    done
8:  mov [rbx], r12
    no
# rdi: cursor → yes and rax, rdx: the next paragraph, up to an empty line
fn next_block
    mov rbx, rdi
    mov r12, [rbx]
    mov rsi, [rbx+8]
    sub rsi, r12
    jz 8f
    mov rdi, r12
    lit rdx, rcx, "\n\n"
    call str_find
    cmp rax, -1
    jne 1f
    mov rdx, [rbx+8]
    mov [rbx], rdx
    sub rdx, r12
    jmp 2f
1:  lea rcx, [r12+rax+2]
    mov [rbx], rcx
    mov rdx, rax
2:  mov rax, r12
    mov ecx, 1
    test ecx, ecx
    done
8:  no

# rdi, rsi: digits → yes and rax: the number
leaf parse_num
    xor eax, eax
    test rsi, rsi
    jz 8f
1:  movzx ecx, byte ptr [rdi]
    sub ecx, '0'
    cmp ecx, 10
    jae 8f
    imul rax, rax, 10
    add rax, rcx
    inc rdi
    dec rsi
    jnz 1b
    mov ecx, 1
    test ecx, ecx
    ret
8:  xor eax, eax
    ret
# rdi, rsi: `12.5` → yes and xmm0: the number
leaf parse_decimal
    xor eax, eax
    mov r8d, 1                  # what to divide by
    xor r9d, r9d                # behind the point
    xor edx, edx                # digits
1:  test rsi, rsi
    jz 5f
    movzx ecx, byte ptr [rdi]
    cmp cl, '.'
    jne 2f
    test r9d, r9d
    jnz 8f
    mov r9d, 1
    jmp 3f
2:  sub ecx, '0'
    cmp ecx, 10
    jae 8f
    inc edx
    cmp edx, 17
    ja 3f
    imul rax, rax, 10
    add rax, rcx
    test r9d, r9d
    jz 3f
    imul r8, r8, 10
3:  inc rdi
    dec rsi
    jmp 1b
5:  test edx, edx
    jz 8f
    cvtsi2sd xmm0, rax
    cvtsi2sd xmm1, r8
    divsd xmm0, xmm1
    mov eax, 1
    test eax, eax
    ret
8:  xor eax, eax
    ret

# ---- paths ----
# rdi, rsi: path → rax, rdx: its last part
leaf path_name
    mov dl, '/'
    call find_last
    lea rcx, [rax+1]
    lea rax, [rdi+rcx]
    mov rdx, rsi
    sub rdx, rcx
    ret
# → rax, rdx: the folder it is in: empty for a name alone, `/` for what is right below it
leaf path_parent
    mov dl, '/'
    call find_last
    test rax, rax
    js 1f
    mov rdx, rax
    mov ecx, 1
    cmovz rdx, rcx
    mov rax, rdi
    ret
1:  xor edx, edx
    mov rax, rdi
    ret
# → rax, rdx: its last part without what follows the last point (a point in front does not count)
fn path_stem
    call path_name
    mov r12, rax
    mov r13, rdx
    inv find_last, r12, r13, '.'
    test rax, rax
    jle 1f
    mov r13, rax
1:  mov rax, r12
    mov rdx, r13
    done
# → rax, rdx: what follows that point; rdx is 0 without one
fn path_ext
    call path_name
    mov r12, rax
    mov r13, rdx
    inv find_last, r12, r13, '.'
    test rax, rax
    jle 1f
    lea rcx, [rax+1]
    lea rax, [r12+rcx]
    mov rdx, r13
    sub rdx, rcx
    done
1:  mov rax, r12
    xor edx, edx
    done
# rdi, rsi: path, rdx, rcx: folder → yes if the path is the folder or below it
fn path_under
    mov r12, rdi
    mov r13, rsi
    mov r14, rcx
    test rcx, rcx
    jz 8f
    call str_starts
    jno 8f
    cmp r13, r14
    je 9f
    cmp byte ptr [r12+r14-1], '/'
    je 9f
    cmp byte ptr [r12+r14], '/'
    je 9f
8:  no
9:  yes
# rdi, rsi: folder, rdx, rcx: name → rax, rdx: a new string with both
fn join
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    lea rdi, [r13+r15+2]
    call alloc
    mov rbx, rax
    mov rdi, rax
    mov rsi, r12
    mov rcx, r13
    rep movsb
    test r13, r13
    jz 1f
    cmp byte ptr [rdi-1], '/'
    je 1f
    mov byte ptr [rdi], '/'
    inc rdi
1:  mov rsi, r14
    mov rcx, r15
    rep movsb
    mov byte ptr [rdi], 0
    mov rdx, rdi
    sub rdx, rbx
    mov rax, rbx
    test rax, rax
    done
# Two strings after each other, as a new one
fn concat
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    lea rdi, [r13+r15+1]
    call alloc
    mov rbx, rax
    mov rdi, rax
    mov rsi, r12
    mov rcx, r13
    rep movsb
    mov rsi, r14
    mov rcx, r15
    rep movsb
    mov byte ptr [rdi], 0
    mov rdx, rdi
    sub rdx, rbx
    mov rax, rbx
    test rax, rax
    done

# ---- letters ----
# rdi: text → eax: the character there, edx: its bytes. What is no UTF-8 counts as one byte.
leaf utf8_get
    movzx eax, byte ptr [rdi]
    mov edx, 1
    cmp al, 0xc0
    jb 9f
    cmp al, 0xe0
    jae 1f
    movzx ecx, byte ptr [rdi+1]
    mov r8d, ecx
    and r8d, 0xc0
    cmp r8d, 0x80
    jne 9f
    and eax, 0x1f
    shl eax, 6
    and ecx, 0x3f
    or eax, ecx
    mov edx, 2
    ret
1:  cmp al, 0xf0
    jae 2f
    movzx ecx, byte ptr [rdi+1]
    movzx r8d, byte ptr [rdi+2]
    mov r9d, ecx
    and r9d, 0xc0
    cmp r9d, 0x80
    jne 9f
    mov r9d, r8d
    and r9d, 0xc0
    cmp r9d, 0x80
    jne 9f
    and eax, 0x0f
    shl eax, 12
    and ecx, 0x3f
    shl ecx, 6
    or eax, ecx
    and r8d, 0x3f
    or eax, r8d
    mov edx, 3
    ret
2:  cmp al, 0xf8
    jae 9f
    movzx ecx, byte ptr [rdi+1]
    mov r9d, ecx
    and r9d, 0xc0
    cmp r9d, 0x80
    jne 9f
    and eax, 7
    shl eax, 18
    and ecx, 0x3f
    shl ecx, 12
    or eax, ecx
    movzx ecx, byte ptr [rdi+2]
    and ecx, 0x3f
    shl ecx, 6
    or eax, ecx
    movzx ecx, byte ptr [rdi+3]
    and ecx, 0x3f
    or eax, ecx
    mov edx, 4
9:  ret

# eax: a character → eax: in lower case (Latin, Greek, Cyrillic). Its length in UTF-8 stays the same.
leaf char_lower
    cmp eax, 0x80
    jae 1f
    lea ecx, [rax-'A']
    cmp ecx, 26
    jae 9f
    add eax, 32
    ret
1:  lea ecx, [rax-0xc0]
    cmp ecx, 0x1f
    jae 2f
    cmp eax, 0xd7
    je 9f
    add eax, 32
    ret
2:  lea ecx, [rax-0x100]
    cmp ecx, 0x30
    jb 21f
    lea ecx, [rax-0x14a]
    cmp ecx, 0x2e
    jae 3f
21: or eax, 1
    ret
3:  lea ecx, [rax-0x391]
    cmp ecx, 0x19
    jae 4f
    add eax, 32
    ret
4:  lea ecx, [rax-0x410]
    cmp ecx, 0x20
    jae 5f
    add eax, 32
    ret
5:  lea ecx, [rax-0x400]
    cmp ecx, 0x10
    jae 9f
    add eax, 80
9:  ret

# eax: a character → yes if it is a letter or a digit
leaf is_alnum
    cmp eax, 0x80
    jae 2f
    lea ecx, [rax-'0']
    cmp ecx, 10
    jb 8f
    mov ecx, eax
    or ecx, 32
    sub ecx, 'a'
    cmp ecx, 26
    jb 8f
1:  xor eax, eax
    ret
2:  cmp eax, 0xaa
    je 8f
    cmp eax, 0xb5
    je 8f
    cmp eax, 0xc0
    jb 1b
    cmp eax, 0xd7
    je 1b
    cmp eax, 0xf7
    je 1b
    cmp eax, 0x2000
    jb 8f
    cmp eax, 0x2c00
    jb 1b
    cmp eax, 0x3040
    jae 3f
    cmp eax, 0x2e00
    jb 8f
    jmp 1b
3:  cmp eax, 0xd800
    jb 8f
    cmp eax, 0xf900
    jb 1b
    cmp eax, 0xfe00
    jb 8f
    cmp eax, 0xff10
    jb 1b
    cmp eax, 0xffdd
    jb 8f
    cmp eax, 0x10000
    jb 1b
    cmp eax, 0x1f000
    jb 8f
    cmp eax, 0x20000
    jb 1b
8:  mov eax, 1
    test eax, eax
    ret

# rdi: where to, eax: a character → rdi: behind it
leaf utf8_put
    cmp eax, 0x80
    jae 1f
    mov [rdi], al
    inc rdi
    ret
1:  cmp eax, 0x800
    jae 2f
    mov ecx, eax
    shr ecx, 6
    or ecx, 0xc0
    mov [rdi], cl
    and eax, 0x3f
    or eax, 0x80
    mov [rdi+1], al
    add rdi, 2
    ret
2:  cmp eax, 0x10000
    jae 3f
    mov ecx, eax
    shr ecx, 12
    or ecx, 0xe0
    mov [rdi], cl
    mov ecx, eax
    shr ecx, 6
    and ecx, 0x3f
    or ecx, 0x80
    mov [rdi+1], cl
    and eax, 0x3f
    or eax, 0x80
    mov [rdi+2], al
    add rdi, 3
    ret
3:  mov ecx, eax
    shr ecx, 18
    or ecx, 0xf0
    mov [rdi], cl
    mov ecx, eax
    shr ecx, 12
    and ecx, 0x3f
    or ecx, 0x80
    mov [rdi+1], cl
    mov ecx, eax
    shr ecx, 6
    and ecx, 0x3f
    or ecx, 0x80
    mov [rdi+2], cl
    and eax, 0x3f
    or eax, 0x80
    mov [rdi+3], al
    add rdi, 4
    ret

# rdi, rsi → rax, rdx: a new string in lower case; edi: 1 to leave out all but letters and digits (see `normal`)
fn fold, 1
    mov r12, rdi
    lea r13, [rdi+rsi]
    mov r14, rdx
    lea rdi, [rsi+8]
    call alloc
    mov rbx, rax
    mov r15, rax
1:  cmp r12, r13
    jae 4f
    mov rdi, r12
    call utf8_get
    add r12, rdx
    test r14, r14
    jz 2f
    push rax
    push rax
    call is_alnum
    pop rax
    pop rax
    jno 1b
2:  cmp edx, 1
    jne 3f
    cmp eax, 0x80
    jb 3f
    mov [r15], al               # not UTF-8: as it is
    inc r15
    jmp 1b
3:  call char_lower
    mov rdi, r15
    call utf8_put
    mov r15, rdi
    jmp 1b
4:  mov byte ptr [r15], 0
    mov rax, rbx
    mov rdx, r15
    sub rdx, rbx
    test rax, rax
    done
leaf lower
    xor edx, edx
    jmp fold
# Lower case letters and digits only: `Canvas Studio`, `canvas-studio` and `CanvasStudio` are one name.
leaf normal
    mov edx, 1
    jmp fold
