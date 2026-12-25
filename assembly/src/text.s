# Text put together bit by bit. `sb_begin` starts one, `sb_…` add to it, `sb_end` hands it over as a new string. One can be started
# inside another.
.include "macros.inc"

.section .bss
.balign 8
.globl sb_at
sb_at: .skip 8
sb_starts: .skip 8*64
sb_depth: .skip 8

leaf sb_init
    mov edi, 0x20000000
    call map_private
    mov [sb_at], rax
    mov qword ptr [sb_depth], 0
    ret
leaf sb_begin
    mov rax, [sb_depth]
    mov rcx, [sb_at]
    mov [sb_starts+rax*8], rcx
    inc qword ptr [sb_depth]
    ret
# → rax, rdx: the text, in memory that stays
leaf sb_end
    dec qword ptr [sb_depth]
    mov rax, [sb_depth]
    mov rdi, [sb_starts+rax*8]
    mov rsi, [sb_at]
    mov [sb_at], rdi
    sub rsi, rdi
    jmp dup
# → rax, rdx: the text where it is: it stays only until the next one is begun
leaf sb_peek
    dec qword ptr [sb_depth]
    mov rax, [sb_depth]
    mov rax, [sb_starts+rax*8]
    mov rdx, [sb_at]
    mov byte ptr [rdx], 0
    mov [sb_at], rax
    sub rdx, rax
    ret
# → rax: bytes so far
leaf sb_len
    mov rcx, [sb_depth]
    mov rax, [sb_at]
    sub rax, [sb_starts+rcx*8-8]
    ret
# rdi, rsi: adds this
leaf sb_str
    mov rcx, rsi
    mov rsi, rdi
    mov rdi, [sb_at]
    rep movsb
    mov [sb_at], rdi
    ret
# dil: adds this byte
leaf sb_char
    mov rax, [sb_at]
    mov [rax], dil
    inc rax
    mov [sb_at], rax
    ret
# edi: adds this character
leaf sb_utf8
    mov eax, edi
    mov rdi, [sb_at]
    call utf8_put
    mov [sb_at], rdi
    ret
# rdi: adds this number
leaf sb_num
    mov rax, rdi
    mov rdi, [sb_at]
    xor r8d, r8d
    test rax, rax
    jns 1f
    neg rax
    mov byte ptr [rdi], '-'
    inc rdi
1:  mov ecx, 10
2:  xor edx, edx
    div rcx
    add edx, '0'
    push rdx
    inc r8d
    test rax, rax
    jnz 2b
3:  pop rdx
    mov [rdi], dl
    inc rdi
    dec r8d
    jnz 3b
    mov [sb_at], rdi
    ret
# rdi: number, esi: at least that many digits
leaf sb_num_pad
    mov rax, rdi
    mov ecx, 10
    xor r8d, r8d
1:  inc r8d
    xor edx, edx
    div rcx
    test rax, rax
    jnz 1b
    mov rcx, [sb_at]
2:  cmp r8d, esi
    jae 3f
    mov byte ptr [rcx], '0'
    inc rcx
    dec esi
    jmp 2b
3:  mov [sb_at], rcx
    jmp sb_num
# rdi: adds this number in hexadecimal
leaf sb_hex
    mov rax, [sb_at]
    mov rcx, rdi
    or rcx, 1
    bsr rcx, rcx
    and ecx, 0x3c
1:  mov rdx, rdi
    shr rdx, cl
    and edx, 15
    movzx edx, byte ptr [hexdigits+rdx]
    mov [rax], dl
    inc rax
    sub ecx, 4
    jns 1b
    mov [sb_at], rax
    ret
.section .rodata
hexdigits: .ascii "0123456789abcdef"

# xmm0: adds this with one digit behind the point
leaf sb_tenth
    mulsd xmm0, [ten]
    cvtsd2si rax, xmm0
    xor edx, edx
    mov ecx, 10
    div rcx
    push rdx
    mov rdi, rax
    call sb_num
    mov dil, '.'
    call sb_char
    pop rdi
    add edi, '0'
    jmp sb_char
.section .rodata
.balign 8
ten: .double 10
thousand: .double 1000
nearly: .double 999.5
units: .ascii " B  kB MB GB TB "

# rdi: adds these bytes as `1.2 MB`, in the units GNOME writes
fn sb_size
    mov r12, rdi
    cvtsi2sd xmm0, rdi
    xor ebx, ebx
1:  comisd xmm0, [nearly]
    jb 2f
    cmp ebx, 4
    jae 2f
    divsd xmm0, [thousand]
    inc ebx
    jmp 1b
2:  test ebx, ebx
    jnz 3f
    inv sb_num, r12
    say_ " B"
    done
3:  cmp ebx, 1
    jne 4f
    cvtsd2si rdi, xmm0
    call sb_num
    say_ " kB"
    done
4:  call sb_tenth
    mov dil, 32
    call sb_char
    lea edi, [rbx+rbx*2]
    movzx edi, byte ptr [units+rdi+1]
    cmp ebx, 1
    call sb_char
    mov dil, 'B'
    call sb_char
    done

# rdi: → rax, rdx: these bytes in words
fn human_size
    mov r12, rdi
    call sb_begin
    inv sb_size, r12
    call sb_end
    done

# rdi: fd: writes the text begun last there and starts it again
fn sb_flush
    mov r12, rdi
    mov rcx, [sb_depth]
    mov r13, [sb_starts+rcx*8-8]
    mov rdx, [sb_at]
    sub rdx, r13
    inv write_all, r12, r13
    mov [sb_at], r13
    done
