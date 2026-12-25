# What the kernel is asked for. Paths come as a place and a length like all strings, and are given a zero at their end here.
.include "macros.inc"

.section .bss
.balign 16
zbuf: .skip 4*4112
zturn: .skip 8

# rdi, rsi: a path → rax: the same with a zero at its end. Four of them can be in use at once.
leaf cz
    mov rax, [zturn]
    lea rcx, [rax+1]
    and rcx, 3
    mov [zturn], rcx
    imul rax, rax, 4112
    add rax, offset zbuf
    mov rcx, rsi
    mov esi, 4100
    cmp rcx, rsi
    cmova rcx, rsi
    mov rsi, rdi
    mov rdi, rax
    rep movsb
    mov byte ptr [rdi], 0
    ret

# rdi, rsi: path, rdx: flags, rcx: mode → rax: file descriptor, or below 0
leaf sys_open
    push rdx
    push rcx
    call cz
    pop r10
    pop rdx
    mov rsi, rax
    mov edi, -100
    or edx, 0x80000
    sys 257
    test rax, rax
    ret

leaf sys_close
    sys 3
    ret

leaf sys_read
    sys 0
    test rax, rax
    ret

leaf sys_write
    sys 1
    test rax, rax
    ret

# rdi: fd, rsi, rdx: everything of this. → yes when all of it was written
fn write_all
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
1:  test r14, r14
    jz 3f
    inv sys_write, r12, r13, r14
    cmp rax, -4
    je 1b
    test rax, rax
    jle 2f
    add r13, rax
    sub r14, rax
    jmp 1b
2:  no
3:  yes

# rdi, rsi: path, rdx: 144 bytes for the answer; links are followed → yes if it is there
leaf stat_path
    push rdx
    call cz
    pop rsi
    mov rdi, rax
    sys 4
    test eax, eax
    sete al
    movzx eax, al
    test eax, eax
    ret

leaf lstat_path
    push rdx
    call cz
    pop rsi
    mov rdi, rax
    sys 6
    test eax, eax
    sete al
    movzx eax, al
    test eax, eax
    ret

.set ST_INO, 8
.set ST_MODE, 24
.set ST_SIZE, 48
.set ST_BLOCKS, 64
.set ST_MTIME, 88
.set ST_CTIME, 104

.section .bss
statbuf: .skip 144

# rdi, rsi: path → yes if there is something, whatever a link points at
leaf exists
    mov edx, offset statbuf
    jmp stat_path
leaf lexists
    mov edx, offset statbuf
    jmp lstat_path
leaf is_file
    mov edx, offset statbuf
    call stat_path
    jz 1f
    mov eax, [statbuf+ST_MODE]
    and eax, 0170000
    cmp eax, 0100000
    sete al
    movzx eax, al
1:  test eax, eax
    ret
leaf is_dir
    mov edx, offset statbuf
    call stat_path
    jz 1f
    mov eax, [statbuf+ST_MODE]
    and eax, 0170000
    cmp eax, 0040000
    sete al
    movzx eax, al
1:  test eax, eax
    ret
leaf is_link
    mov edx, offset statbuf
    call lstat_path
    jz 1f
    mov eax, [statbuf+ST_MODE]
    and eax, 0170000
    cmp eax, 0120000
    sete al
    movzx eax, al
1:  test eax, eax
    ret
# rdi, rsi: path → rax: seconds since 1970, or -1
leaf mtime
    mov edx, offset statbuf
    call stat_path
    jz 1f
    mov rax, [statbuf+ST_MTIME]
    ret
1:  mov rax, -1
    ret

leaf unlink_path
    call cz
    mov rdi, rax
    sys 87
    test rax, rax
    ret
leaf rmdir_path
    call cz
    mov rdi, rax
    sys 84
    test rax, rax
    ret
# rdi, rsi: from, rdx, rcx: to
leaf rename_path
    push rdx
    push rcx
    call cz
    pop rsi
    pop rdi
    push rax
    call cz
    mov rsi, rax
    pop rdi
    sys 82
    test rax, rax
    ret
# rdi, rsi: path, rdx: mode
leaf mkdir_path
    push rdx
    call cz
    pop rsi
    mov rdi, rax
    sys 83
    ret
# Makes a folder and those above it.
fn mkdirs
    mov r12, rdi
    mov r13, rsi
    inv is_dir, r12, r13
    jyes 9f
    inv path_parent, r12, r13
    test rdx, rdx
    jz 1f
    cmp rdx, r13
    je 1f
    inv mkdirs, rax, rdx
1:  inv mkdir_path, r12, r13, 0755
9:  done

# rdi, rsi: a link → rax, rdx: what it says, or 0
fn readlink_path
    call cz
    mov r12, rax
    mov edi, 4096
    call alloc
    mov rbx, rax
    mov rdi, r12
    mov rsi, rbx
    mov edx, 4095
    sys 89
    test rax, rax
    js 1f
    mov rdx, rax
    mov byte ptr [rbx+rdx], 0
    mov rax, rbx
    # (gives back what it did not need)
    lea rcx, [rbx+rdx+8]
    and rcx, -8
    mov [heap_at], rcx
    done
1:  mov [heap_at], rbx
    no

# rdi, rsi: path → rax, rdx: the same without links, or 0 when there is nothing
fn realpath, 8
    mov edx, 0x200000
    xor ecx, ecx
    call sys_open
    js 1f
    mov r12, rax
    call sb_begin
    say_ "/proc/self/fd/"
    inv sb_num, r12
    call sb_end
    inv readlink_path, rax, rdx
    mov r13, rax
    mov r14, rdx
    inv sys_close, r12
    mov rax, r13
    mov rdx, r14
    test rax, rax
    done
1:  no

leaf now
    sub rsp, 24
    xor edi, edi
    mov rsi, rsp
    sys 228
    mov rax, [rsp]
    add rsp, 24
    ret
# → rax: milliseconds of a clock that only goes on
leaf ticks
    sub rsp, 24
    mov edi, 1
    mov rsi, rsp
    sys 228
    mov rax, [rsp]
    imul rax, rax, 1000
    mov rcx, rax
    mov rax, [rsp+8]
    xor edx, edx
    mov esi, 1000000
    div rsi
    add rax, rcx
    add rsp, 24
    ret
leaf ticks_us
    sub rsp, 24
    mov edi, 1
    mov rsi, rsp
    sys 228
    mov rax, [rsp]
    imul rax, rax, 1000000
    mov rcx, rax
    mov rax, [rsp+8]
    xor edx, edx
    mov esi, 1000
    div rsi
    add rax, rcx
    add rsp, 24
    ret
# rdi: milliseconds
leaf sleep_ms
    sub rsp, 24
    mov rax, rdi
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov [rsp], rax
    imul rdx, rdx, 1000000
    mov [rsp+8], rdx
    mov rdi, rsp
    xor esi, esi
    sys 35
    add rsp, 24
    ret
leaf getpid
    sys 39
    ret
leaf exit
    sys 231
    hlt
leaf fork
    sys 57
    test rax, rax
    ret
# rdi: pid, rsi: signal
leaf kill
    sys 62
    ret
# rdi: pid → rax: 0 to 255 as it ended, 256 and more by a signal
leaf wait_for
    push rbx
    mov rbx, rdi
    sub rsp, 16
1:  mov rdi, rbx
    mov rsi, rsp
    xor edx, edx
    xor r10d, r10d
    sys 61
    cmp rax, -4
    je 1b
    test rax, rax
    js 3f
    mov eax, [rsp]
    test al, 0x7f
    jnz 2f
    shr eax, 8
    and eax, 255
    jmp 4f
2:  and eax, 0x7f
    add eax, 256
    jmp 4f
3:  mov eax, 255
4:  add rsp, 16
    pop rbx
    ret
# rdi: places for two descriptors (32 bit each), rsi: flags
leaf pipe2
    sys 293
    test rax, rax
    ret
# rdi: pollfds, rsi: how many, rdx: milliseconds or -1
leaf poll
    sys 7
    test rax, rax
    ret
# rdi: bytes → rax: fresh memory only this process and its children after fork see
leaf map_private
    mov rsi, rdi
    xor edi, edi
    mov edx, 3
    mov r10d, 0x4022
    mov r8, -1
    xor r9d, r9d
    sys 9
    ret
# The same, shared with the children: what they write is seen here.
leaf map_shared
    mov rsi, rdi
    xor edi, edi
    mov edx, 3
    mov r10d, 0x4021
    mov r8, -1
    xor r9d, r9d
    sys 9
    ret
leaf unmap
    sys 11
    ret
