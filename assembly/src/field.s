# The field to search in: one line of text that can be edited.
.include "macros.inc"
.include "ui.inc"
.set MOST_TEXT, 1000

.section .bss
.balign 8
.globl query, query_len
query: .skip 1024                   # what is searched for
query_len: .skip 8
.globl field_at, field_from
field_at: .skip 8                   # where the cursor is, in bytes
field_from: .skip 8                 # the other end of what is selected, or the same place
field_x: .skip 4                    # where the text begins on the screen, in units
field_room: .skip 4                 # and how wide what can be seen of it is
field_shift: .skip 4                # how far a long text is moved to the left
sh_line: .skip 4

# Where in the line that was shaped last a byte of the text is. rax: byte → eax: units from its start. Changes rcx.
leaf x_of
    xor ecx, ecx
1:  cmp rcx, [sh_count]
    jae 2f
    cmp [sh_at+rcx*4], eax
    jae 2f
    inc ecx
    jmp 1b
2:  cvttss2si eax, dword ptr [sh_x+rcx*4]
    ret

# The field with its icon, in the box
fn search_field, 10
    keep_box rbp+v1
    mov edi, offset do_field
    xor esi, esi
    mov edx, Z_TAB|Z_FIELD|C_TEXT<<8
    xor ecx, ecx
    xor r8d, r8d
    call zone
    fill P_CONTENT, ROUND
    mov edi, [pal+P_BORDER]
    cmp qword ptr [focus], offset do_field
    jne 1f
    mov edi, [pal+P_ACCENT]
    movss xmm0, [f_06]
    call faded
    mov edi, eax
1:  mov esi, ROUND
    call box_edge
    mov edi, I_SEARCH
    mov esi, [bx_x]
    add esi, 15*U
    mov edx, [bx_y]
    add edx, 10*U+U/2
    mov ecx, 15*U
    mov r8d, [pal+P_TEXT3]
    call icon
    mov r12d, [bx_x]
    add r12d, 40*U                  # the text
    mov r13d, [bx_y]
    add r13d, 8*U+U/2
    mov r14d, [bx_x]
    add r14d, [bx_w]
    sub r14d, 7*U                   # its end
    cmp qword ptr [query_len], 0
    je 2f
    # it can be emptied
    sub r14d, 24*U
    mov ecx, [bx_y]
    add ecx, 6*U
    at r14d, ecx, 24*U, 24*U
    mov edi, offset do_clear
    xor esi, esi
    mov edx, I_X
    lit rcx, r8, "Clear search"
    mov r9d, 16*U
    call icon_button
    sub r14d, 10*U
2:  sub r14d, r12d                  # room
    mov [field_x], r12d
    mov [field_room], r14d
    style 13*U, REGULAR, P_TEXT3
    cmp qword ptr [query_len], 0
    jne 3f
    mov dword ptr [field_shift], 0
    lit rdi, rsi, "Search apps"
    mov edx, r12d
    mov ecx, r13d
    mov r8d, r14d
    call put_cut
    xor ebx, ebx
    jmp 7f
3:  mov eax, [pal+P_TEXT]
    mov [ts_color], eax
    lea ecx, [r13-U]
    at r12d, ecx, r14d, 21*U
    lea rdi, [rbp+v7]
    call view_in
    inv shape, "offset query", [query_len]
    # so far to the left that the cursor can be seen
    mov rax, [field_at]
    call x_of
    mov ebx, eax
    lea ecx, [rax+2*U]
    sub ecx, r14d
    mov edx, [field_shift]
    cmp edx, ecx
    cmovl edx, ecx
    cmp edx, eax
    cmovg edx, eax
    test edx, edx
    mov ecx, 0
    cmovs edx, ecx
    mov [field_shift], edx
    sub ebx, edx
    # what is selected
    mov rax, [field_at]
    cmp rax, [field_from]
    je 5f
    call x_of
    mov r15d, eax
    mov rax, [field_from]
    call x_of
    cmp r15d, eax
    jle 4f
    xchg r15d, eax
4:  sub eax, r15d
    sub r15d, [field_shift]
    add r15d, r12d
    mov esi, eax
    at r15d, r13d, esi, 19*U
    mov edi, [pal+P_ACCENT]
    movss xmm0, [f_03]
    call faded
    mov edi, eax
    xor esi, esi
    call box_fill
5:  mov edi, r12d
    sub edi, [field_shift]
    mov esi, r13d
    xor edx, edx
    mov ecx, [sh_count]
    call put_shaped
    lea rdi, [rbp+v7]
    call view_out
7:  # the cursor
    cmp qword ptr [focus], offset do_field
    jne 9f
    mov rax, [field_at]
    cmp rax, [field_from]
    jne 9f
    lea eax, [r12+rbx]
    at eax, r13d, U+U/2, 19*U
    fill P_ACCENT
9:  take_box rbp+v1
    done
.section .rodata
.balign 4
f_06: .float 0.6
f_03: .float 0.3
.text

# ---- editing ----
# The text is another one now
leaf query_changed
    mov qword ptr [on_settings], 0
    mov qword ptr [scroll], 0
    sub rsp, 8
    call update_rows
    add rsp, 8
    jmp damage_all

# rdi, rsi: takes the place of what is selected
fn field_put
    mov r12, rdi
    mov r13, rsi
    mov rbx, [field_at]
    mov r14, [field_from]
    cmp rbx, r14
    jbe 1f
    xchg rbx, r14
1:  # rbx to r14 goes
    mov rax, [query_len]
    sub rax, r14
    add rax, rbx
    mov rcx, MOST_TEXT
    sub rcx, rax                    # what there is room for
    cmp r13, rcx
    jbe 3f
    mov r13, rcx
2:  test r13, r13                   # (not half a letter)
    jz 3f
    mov al, [r12+r13]
    and al, 0xc0
    cmp al, 0x80
    jne 3f
    dec r13
    jmp 2b
3:  # what is behind it, first to where it cannot be in the way
    mov r15, [query_len]
    sub r15, r14
    mov edi, offset field_rest
    lea rsi, [query+r14]
    mov rcx, r15
    rep movsb
    lea rdi, [query+rbx]
    mov rsi, r12
    mov rcx, r13
    rep movsb
    mov [field_at], rdi
    sub qword ptr [field_at], offset query
    mov rsi, offset field_rest
    mov rcx, r15
    rep movsb
    mov byte ptr [rdi], 0
    sub rdi, offset query
    mov [query_len], rdi
    mov rax, [field_at]
    mov [field_from], rax
    call query_changed
    done
.section .bss
field_rest: .skip 1024

# What was typed or pasted. rdi, rsi: text; the ends of lines become spaces
fn field_type, 2
    mov r12, rdi
    mov r13, rsi
    cmp r13, MOST_TEXT
    jbe 1f
    mov r13d, MOST_TEXT
1:  call heap_mark
    mov [rbp+v0], rax
    inv dup, r12, r13
    mov r12, rax
    xor ecx, ecx
2:  cmp rcx, r13
    jae 3f
    cmp byte ptr [r12+rcx], 32
    jae 21f
    mov byte ptr [r12+rcx], 32
21: inc rcx
    jmp 2b
3:  inv field_put, r12, r13
    mov rdi, [rbp+v0]
    call heap_release
    done
# Empties it
leaf field_clear
    mov qword ptr [field_from], 0
    mov rax, [query_len]
    mov [field_at], rax
    xor edi, edi
    xor esi, esi
    jmp field_put

# rax: a place → rax: that of the letter before
leaf letter_before
1:  test rax, rax
    jz 9f
    dec rax
    movzx ecx, byte ptr [query+rax]
    and ecx, 0xc0
    cmp ecx, 0x80
    je 1b
    # (accents that stand alone belong to the letter before)
    movzx ecx, byte ptr [query+rax]
    cmp ecx, 0xcc
    je 1b
    cmp ecx, 0xcd
    jne 9f
    cmp byte ptr [query+rax+1], 0xb0
    jb 1b
9:  ret
leaf letter_after
1:  cmp rax, [query_len]
    jae 9f
    inc rax
    movzx ecx, byte ptr [query+rax]
    mov edx, ecx
    and ecx, 0xc0
    cmp ecx, 0x80
    je 1b
    cmp edx, 0xcc
    je 1b
    cmp edx, 0xcd
    jne 9f
    cmp byte ptr [query+rax+1], 0xb0
    jb 1b
9:  ret
# rax: a place → yes if a letter or a digit is there
leaf in_word
    push rax
    cmp rax, [query_len]
    jae 8f
    lea rdi, [query+rax]
    call utf8_get
    call is_alnum
    pop rax
    ret
8:  xor eax, eax
    pop rax
    ret
# rax: a place → rax: where the word before it begins
fn word_before
    mov rbx, rax
1:  test rbx, rbx
    jz 9f
    mov rax, rbx
    call letter_before
    call in_word
    jnz 2f
    mov rbx, rax
    jmp 1b
2:  mov rbx, rax
    test rbx, rbx
    jz 9f
    call letter_before
    call in_word
    jnz 2b
9:  mov rax, rbx
    done
# rax: a place → rax: where the word after it ends
fn word_after
    mov rbx, rax
1:  cmp rbx, [query_len]
    jae 9f
    mov rax, rbx
    call in_word
    jnz 2f
    call letter_after
    mov rbx, rax
    jmp 1b
2:  mov rax, rbx
    call letter_after
    mov rbx, rax
    call in_word
    jnz 2b
9:  mov rax, rbx
    done

.set SHIFT, 1
.set CTRL, 4
# A key while the field has the keyboard. edi: which (see keys.s), esi: SHIFT, CTRL → yes if it was for the field
fn field_key
    mov ebx, edi
    mov r12d, esi
    cmp ebx, 0xff08                 # back
    je 10f
    cmp ebx, 0xffff                 # delete
    je 12f
    cmp ebx, 0xff51                 # left
    je 20f
    cmp ebx, 0xff53                 # right
    je 22f
    cmp ebx, 0xff50                 # home
    je 24f
    cmp ebx, 0xff57                 # end
    je 25f
    test r12d, CTRL
    jz 9f
    or ebx, 32
    cmp ebx, 'a'
    je 30f
    cmp ebx, 'c'
    je 31f
    cmp ebx, 'x'
    je 32f
    cmp ebx, 'v'
    je 33f
9:  no
10: mov rax, [field_at]
    cmp rax, [field_from]
    jne 13f
    test r12d, CTRL
    jz 11f
    call word_before
    jmp 14f
11: call letter_before
    jmp 14f
12: mov rax, [field_at]
    cmp rax, [field_from]
    jne 13f
    call letter_after
14: mov [field_from], rax
13: xor edi, edi
    xor esi, esi
    call field_put
    jmp 8f
20: mov rax, [field_at]
    test r12d, CTRL
    jnz 21f
    test r12d, SHIFT
    jnz 201f
    cmp rax, [field_from]
    je 201f
    cmp rax, [field_from]           # to the start of what is selected
    cmova rax, [field_from]
    jmp 26f
201: call letter_before
    jmp 26f
21: call word_before
    jmp 26f
22: mov rax, [field_at]
    test r12d, CTRL
    jnz 23f
    test r12d, SHIFT
    jnz 221f
    cmp rax, [field_from]
    je 221f
    cmp rax, [field_from]
    cmovb rax, [field_from]
    jmp 26f
221: call letter_after
    jmp 26f
23: call word_after
    jmp 26f
24: xor eax, eax
    jmp 26f
25: mov rax, [query_len]
26: mov [field_at], rax
    test r12d, SHIFT
    jnz 7f
    mov [field_from], rax
7:  call damage_all
8:  yes
30: mov qword ptr [field_from], 0
    mov rax, [query_len]
    mov [field_at], rax
    jmp 7b
31: call copy_selected
    jmp 8b
32: call copy_selected
    jno 8b
    jmp 13b
33: call clip_paste
    jmp 8b
# → yes if something is selected; it is on the clipboard then
fn copy_selected
    mov rax, [field_at]
    mov rcx, [field_from]
    cmp rax, rcx
    je 9f
    jb 1f
    xchg rax, rcx
1:  lea rdi, [query+rax]
    mov rsi, rcx
    sub rsi, rax
    call clip_copy
    yes
9:  no

# ---- the pointer in it ----
# edi: where it is, in units → rax: the place in the text that is closest
fn field_place
    mov ebx, edi
    sub ebx, [field_x]
    add ebx, [field_shift]
    style 13*U, REGULAR, P_TEXT
    inv shape, "offset query", [query_len]
    cvtsi2ss xmm0, ebx
    xor ecx, ecx
1:  cmp rcx, [sh_count]
    jae 2f
    movss xmm1, [sh_x+rcx*4]
    addss xmm1, [sh_x+rcx*4+4]
    mulss xmm1, [f_05]
    ucomiss xmm0, xmm1
    jb 2f
    inc ecx
    jmp 1b
2:  mov eax, [sh_at+rcx*4]
    done
.section .rodata
.balign 4
f_05: .float 0.5
# The button was pressed there. edi: units, esi: how many times in a row, edx: SHIFT
fn field_press
    mov r12d, esi
    mov r13d, edx
    call field_place
    cmp r12d, 2
    jae 2f
    mov [field_at], rax
    test r13d, SHIFT
    jnz 3f
    mov [field_from], rax
    jmp 3f
2:  mov qword ptr [field_from], 0
    mov rax, [query_len]
    mov [field_at], rax
3:  call damage_all
    done
# The pointer moves while it is held
fn field_drag
    call field_place
    cmp rax, [field_at]
    je 9f
    mov [field_at], rax
    call damage_all
9:  done
