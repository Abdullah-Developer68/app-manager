# Whole files and folders.
.include "macros.inc"

# rdi, rsi: path → rax, rdx: what is in it, with a zero behind; rax is 0 if it could not be read
fn read_file
    xor edx, edx
    xor ecx, ecx
    call sys_open
    js 9f
    mov r12, rax
    mov rbx, [heap_at]
    mov r13, rbx                    # read up to here
    # (it is read straight to where the next string goes; nothing else is made meanwhile)
1:  mov rax, [heap_end]
    sub rax, r13
    mov edx, 0x100000
    cmp rax, rdx
    jbe 3f
    inv sys_read, r12, r13
    cmp rax, -4
    je 1b
    test rax, rax
    js 4f
    jz 3f
    add r13, rax
    jmp 1b
3:  mov byte ptr [r13], 0
    lea rax, [r13+8]
    and rax, -8
    mov [heap_at], rax
    inv sys_close, r12
    mov rax, rbx
    mov rdx, r13
    sub rdx, rbx
    test rax, rax
    done
4:  inv sys_close, r12
9:  no

# rdi, rsi: path, rdx: where to, rcx: how much → rax: bytes read from its start, or below 0
fn read_head
    mov r13, rdx
    mov r14, rcx
    xor edx, edx
    xor ecx, ecx
    call sys_open
    js 9f
    mov r12, rax
    inv sys_read, r12, r13, r14
    mov rbx, rax
    inv sys_close, r12
    mov rax, rbx
9:  test rax, rax
    done

# rdi, rsi: path, rdx, rcx: content, r8: permissions, or 0 for those a file there has → yes if that worked.
# It is written beside and moved into place, so nobody ever reads half of it.
fn write_file, 4
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    mov [rbp+v0], r8
    test r8, r8
    jnz 1f
    mov qword ptr [rbp+v0], 0644
    mov edx, offset wstat
    call stat_path
    jno 1f
    mov eax, [wstat+24]
    and eax, 07777
    mov [rbp+v0], rax
1:  inv path_parent, r12, r13
    inv mkdirs, rax, rdx
    call sb_begin
    inv path_parent, r12, r13
    inv sb_str, rax, rdx
    say_ "/."
    inv path_name, r12, r13
    inv sb_str, rax, rdx
    mov dil, '.'
    call sb_char
    call getpid
    inv sb_num, rax
    call sb_end
    mov [rbp+v1], rax
    mov [rbp+v2], rdx
    inv sys_open, rax, , 0x241, 0600
    js 8f
    mov rbx, rax
    inv write_all, rbx, r14, r15
    jno 7f
    mov rdi, rbx
    mov rsi, [rbp+v0]
    sys 91                          # fchmod
    inv sys_close, rbx
    inv rename_path, [rbp+v1], [rbp+v2], r12, r13
    jnz 6f
    yes
7:  inv sys_close, rbx
6:  inv unlink_path, [rbp+v1], [rbp+v2]
8:  no
.section .bss
.balign 8
wstat: .skip 144

# rdi, rsi: folder → rax: a list of what is in it: name (place, length) and kind (4 folder, 8 file, 10 link). Empty if there is no such
# folder.
fn read_dir, 2
    mov r12, rdi
    mov r13, rsi
    mov edi, DIR_BYTES
    call vec_new
    mov [rbp+v0], rax
    inv sys_open, r12, r13, 0x10000, 0
    js 9f
    mov r12, rax
    mov r13, 0x8000
    inv alloc, r13
    mov [rbp+v1], rax
1:  mov rdi, r12
    mov rsi, [rbp+v1]
    mov rdx, r13
    sys 217
    test rax, rax
    jle 8f
    mov r14, [rbp+v1]
    lea r15, [r14+rax]
2:  cmp r14, r15
    jae 1b
    lea rbx, [r14+19]
    cmp byte ptr [rbx], '.'         # `.` and `..`
    jne 3f
    cmp byte ptr [rbx+1], 0
    je 5f
    cmp word ptr [rbx+1], '.'
    je 5f
3:  xor ecx, ecx
4:  cmp byte ptr [rbx+rcx], 0
    je 41f
    inc rcx
    jmp 4b
41: inv dup, rbx, rcx
    mov rbx, rdx
    push rax
    push rax
    inv vec_push, [rbp+v0]
    pop rcx
    pop rcx
    mov [rax], rcx
    mov [rax+8], rbx
    movzx ecx, byte ptr [r14+18]
    mov [rax+DIR_KIND], rcx
5:  movzx eax, word ptr [r14+16]
    add r14, rax
    jmp 2b
8:  inv sys_close, r12
9:  mov rax, [rbp+v0]
    test rax, rax
    done

# rdi, rsi: a folder, rdx: what read_dir said about something in it → yes if that is a folder (a link to one counts not)
leaf entry_is_dir
    cmp qword ptr [rdx+DIR_KIND], 4
    je 1f
    cmp qword ptr [rdx+DIR_KIND], 0
    je 2f
    xor eax, eax
    ret
1:  mov eax, 1
    test eax, eax
    ret
2:  mov rcx, [rdx+8]
    mov rdx, [rdx]
    call join
    mov rdi, rax
    mov rsi, rdx
    push rdi
    push rsi
    push rsi
    call is_link
    pop rsi
    pop rsi
    pop rdi
    jnz 3f
    jmp is_dir
3:  xor eax, eax
    ret

# rdi, rsi: path → rax: bytes it takes on disk. Links are counted as links, not followed.
fn disk_usage, 20
    mov r12, rdi
    mov r13, rsi
    mov rdx, rbp
    add rdx, v19
    call lstat_path
    jno 9f
    mov r14, [rbp+v19+64]
    shl r14, 9
    mov eax, [rbp+v19+24]
    and eax, 0170000
    cmp eax, 0040000
    jne 8f
    inv read_dir, r12, r13
    mov rbx, [rax+VEC_AT]
    mov r15, [rax+VEC_LEN]
1:  test r15, r15
    jz 8f
    # (what is only needed for this one goes again)
    mov rax, [heap_at]
    mov [rbp+v0], rax
    inv join, r12, r13, [rbx], [rbx+8]
    inv disk_usage, rax, rdx
    add r14, rax
    mov rdi, [rbp+v0]
    mov rcx, [heap_at]
    mov [heap_at], rdi
    sub rcx, rdi
    xor eax, eax
    rep stosb
    add rbx, DIR_BYTES
    dec r15
    jmp 1b
8:  mov rax, r14
    done
9:  xor eax, eax
    done
