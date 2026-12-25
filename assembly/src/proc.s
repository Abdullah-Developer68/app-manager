# Other programs: starting them, listening to them, waiting for their end.
.include "macros.inc"

.section .bss
.balign 8
.globl env_at
env_at: .skip 8                     # the variables this program was given
argv_list: .skip VEC_SIZE
.set CHILD_HEAP, 65536
child_heap: .skip CHILD_HEAP
spare: .skip 32

# rdi: → rax, rdx: the variable of this name (zero at its end), rax 0 if there is none
fn getenv
    xor r13d, r13d
    mov r12, rdi
1:  cmp byte ptr [r12+r13], 0
    je 2f
    inc r13
    jmp 1b
2:  mov rbx, [env_at]
3:  mov r14, [rbx]
    add rbx, 8
    test r14, r14
    jz 9f
    xor ecx, ecx
4:  cmp rcx, r13
    je 5f
    mov al, [r12+rcx]
    cmp al, [r14+rcx]
    jne 3b
    inc rcx
    jmp 4b
5:  cmp byte ptr [r14+rcx], '='
    jne 3b
    lea rax, [r14+rcx+1]
    xor edx, edx
6:  cmp byte ptr [rax+rdx], 0
    je 7f
    inc rdx
    jmp 6b
7:  test rax, rax
    done
9:  no

# ---- the words of a command ----
leaf argv_begin
    mov edi, offset argv_list
    mov esi, 8
    jmp vec_init
leaf argv_add
    push rbx
    call dup
    mov rsi, rax
    mov edi, offset argv_list
    pop rbx
    jmp vec_push_q
# → rax: the command for proc_start
leaf argv_end
    mov edi, offset argv_list
    xor esi, esi
    call vec_push_q
    mov rax, [argv_list+VEC_AT]
    ret

# rdi: words, rsi: how (P_…) → rax: the program, running. Its status is 127 when there is no such program.
fn proc_start, 4
    mov r12, rdi
    mov r13, rsi
    mov edi, PROC_BYTES
    call alloc
    mov r14, rax
    mov qword ptr [r14+PROC_OUTFD], -1
    mov qword ptr [r14+PROC_ERRFD], -1
    mov qword ptr [r14+PROC_INFD], -1
    lea rdi, [rbp+v0]
    mov esi, 0x80000
    call pipe2
    lea rdi, [rbp+v1]
    mov esi, 0x80000
    call pipe2
    test r13, P_IN
    jz 1f
    lea rdi, [rbp+v2]
    mov esi, 0x80000
    call pipe2
1:  # the variables are put together before the fork
    inv proc_env, r13
    mov [rbp+v3], rax
    call fork
    js 8f
    jz 5f
    mov [r14+PROC_PID], rax
    mov edi, [rbp+v0+4]
    call sys_close
    mov edi, [rbp+v1+4]
    call sys_close
    mov eax, [rbp+v0]
    mov [r14+PROC_OUTFD], rax
    mov eax, [rbp+v1]
    mov [r14+PROC_ERRFD], rax
    test r13, P_IN
    jz 2f
    mov edi, [rbp+v2]
    call sys_close
    mov eax, [rbp+v2+4]
    mov [r14+PROC_INFD], rax
2:  mov rax, r14
    done
5:  # the child. When a task starts it, the heap here is one that the task goes on writing into: this process needs a place of its own.
    mov qword ptr [heap_at], offset child_heap
    mov qword ptr [heap_end], offset child_heap+CHILD_HEAP
    test r13, P_GROUP
    jz 51f
    xor edi, edi
    xor esi, esi
    sys 109                         # setpgid
51: test r13, P_IN
    jz 52f
    mov edi, [rbp+v2]
    jmp 53f
52: lit rdi, rsi, "/dev/null"
    xor edx, edx
    xor ecx, ecx
    call sys_open
    mov rdi, rax
53: xor esi, esi
    sys 33                          # dup2
    test r13, P_QUIET
    jz 54f
    lit rdi, rsi, "/dev/null"
    mov edx, 1
    xor ecx, ecx
    call sys_open
    mov rbx, rax
    mov rdi, rbx
    mov esi, 1
    sys 33
    mov rdi, rbx
    mov esi, 2
    sys 33
    jmp 55f
54: mov edi, [rbp+v0+4]
    mov esi, 1
    sys 33
    mov edi, [rbp+v1+4]
    mov esi, 2
    sys 33
55: test r13, P_ROOT
    jz 56f
    xor edi, edi
    xor esi, esi
    sys 116                         # setgroups
    xor edi, edi
    sys 106                         # setgid
    xor edi, edi
    sys 105                         # setuid
56: # signals as they are for everybody
    mov edi, 13
    call signal_default
    mov rdi, r12
    mov rsi, [rbp+v3]
    call exec
    mov edi, 127
    call exit
8:  mov qword ptr [r14+PROC_PID], 0
    mov rax, r14
    done

# rdi: signal
leaf signal_default
    sub rsp, 40
    mov qword ptr [rsp], 0
    mov qword ptr [rsp+8], 0
    mov qword ptr [rsp+16], 0
    mov qword ptr [rsp+24], 0
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    sys 13
    add rsp, 40
    ret

# rdi: words, rsi: variables. Looks along PATH; comes back only when there is no such program.
fn exec, 3
    mov r12, rdi
    mov [rbp+v0], rsi
    mov r13, [r12]
    xor r14d, r14d
1:  cmp byte ptr [r13+r14], 0
    je 2f
    inc r14
    jmp 1b
2:  inv find_byte, r13, r14, '/'
    cmp rax, -1
    je 3f
    inv exec_file, r13, r12, [rbp+v0]
    done
3:  mov edi, offset path_word
    call getenv
    test rax, rax
    jnz 4f
    lit rax, rdx, "/usr/bin:/bin"
4:  mov rbx, rax
    lea r15, [rax+rdx]
5:  cmp rbx, r15
    jae 9f
    mov rsi, r15
    sub rsi, rbx
    inv find_byte, rbx, , ':'
    cmp rax, -1
    jne 6f
    mov rax, r15
    sub rax, rbx
6:  mov [rbp+v1], rax
    call heap_mark
    mov [rbp+v2], rax
    inv join, rbx, [rbp+v1], r13, r14
    inv exec_file, rax, r12, [rbp+v0]
    inv heap_release, [rbp+v2]
    add rbx, [rbp+v1]
    inc rbx
    jmp 5b
9:  done
# rdi: file, rsi: words, rdx: variables
fn exec_file
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    sys 59
    cmp eax, -8
    jne 9f
    # a script that does not say what reads it
    inv vec_new, 8
    mov rbx, rax
    inv vec_push_q, rbx, "offset sh_path"
    inv vec_push_q, rbx, r12
1:  add r13, 8
    inv vec_push_q, rbx, [r13]
    cmp qword ptr [r13], 0
    jne 1b
    mov edi, offset sh_path
    mov rsi, [rbx+VEC_AT]
    mov rdx, r14
    sys 59
9:  done
.section .rodata
sh_path: .asciz "/bin/sh"
path_word: .asciz "PATH"
lc_all: .asciz "LC_ALL=C.UTF-8"
lc_c: .asciz "LC_ALL=C"

# rdi: how (P_…) → rax: the variables for the program
fn proc_env, 4
    mov r12, rdi
    test rdi, P_CUTF8|P_CLANG
    jnz 1f
    mov rax, [env_at]
    done
1:  lea rdi, [rbp+v3]
    mov esi, 8
    call vec_init
    mov rbx, [env_at]
2:  mov r13, [rbx]
    test r13, r13
    jz 4f
    add rbx, 8
    cmp dword ptr [r13], 0x415f434c # LC_A
    jne 3f
    cmp dword ptr [r13+3], 0x3d4c4c41 # ALL=
    je 2b
3:  lea rdi, [rbp+v3]
    mov rsi, r13
    call vec_push_q
    jmp 2b
4:  mov esi, offset lc_all
    mov eax, offset lc_c
    test r12, P_CLANG
    cmovnz rsi, rax
    lea rdi, [rbp+v3]
    call vec_push_q
    lea rdi, [rbp+v3]
    xor esi, esi
    call vec_push_q
    mov rax, [rbp+v3]
    done

# Listens to a program until it has nothing more to say, and waits for its end. rdi: program, rsi: milliseconds it may take, or -1
# → rax: 1 if it was ended because it took longer
fn proc_finish, 8
    .set f_late, v0
    .set f_until, v1
    .set f_fds, v3                  # two pollfds
    .set f_out, v5
    .set f_outn, v6
    .set f_err, v7
    .set f_errn, v4
    mov rbx, rdi
    mov qword ptr [rbp+f_late], 0
    mov qword ptr [rbp+f_until], -1
    cmp rsi, -1
    je 1f
    mov r12, rsi
    call ticks
    add rax, r12
    mov [rbp+f_until], rax
1:  cmp qword ptr [rbx+PROC_PID], 0
    jne 11f
    mov qword ptr [rbx+PROC_STATUS], 127
    xor eax, eax
    done
11: # two lists of pieces: at the end each becomes one text
    mov edi, 1
    call vec_new
    mov r14, rax
    mov edi, 1
    call vec_new
    mov r15, rax
2:  mov rax, [rbx+PROC_OUTFD]
    mov [rbp+f_fds], eax
    mov dword ptr [rbp+f_fds+4], 1
    mov rax, [rbx+PROC_ERRFD]
    mov [rbp+f_fds+8], eax
    mov dword ptr [rbp+f_fds+12], 1
    cmp qword ptr [rbx+PROC_OUTFD], -1
    jne 3f
    cmp qword ptr [rbx+PROC_ERRFD], -1
    je 8f
3:  mov rdx, -1
    mov rcx, [rbp+f_until]
    cmp rcx, -1
    je 4f
    call ticks
    mov rdx, [rbp+f_until]
    sub rdx, rax
    jns 4f
    xor edx, edx
4:  lea rdi, [rbp+f_fds]
    mov esi, 2
    call poll
    cmp rax, -4
    je 2b
    test rax, rax
    jnz 5f
    # too long
    mov qword ptr [rbp+f_late], 1
    inv kill, [rbx+PROC_PID], 9
    mov qword ptr [rbp+f_until], -1
    jmp 2b
5:  cmp word ptr [rbp+f_fds+6], 0
    je 6f
    inv drain, [rbx+PROC_OUTFD], r14
    jnz 6f
    inv sys_close, [rbx+PROC_OUTFD]
    mov qword ptr [rbx+PROC_OUTFD], -1
6:  cmp word ptr [rbp+f_fds+14], 0
    je 2b
    inv drain, [rbx+PROC_ERRFD], r15
    jnz 2b
    inv sys_close, [rbx+PROC_ERRFD]
    mov qword ptr [rbx+PROC_ERRFD], -1
    jmp 2b
8:  mov rax, [r14+VEC_AT]
    mov rcx, [r14+VEC_LEN]
    mov [rbx+PROC_OUT], rax
    mov [rbx+PROC_OUT+8], rcx
    mov rax, [r15+VEC_AT]
    mov rcx, [r15+VEC_LEN]
    mov [rbx+PROC_ERR], rax
    mov [rbx+PROC_ERR+8], rcx
    cmp qword ptr [rbx+PROC_INFD], -1
    je 9f
    inv sys_close, [rbx+PROC_INFD]
    mov qword ptr [rbx+PROC_INFD], -1
9:  inv wait_for, [rbx+PROC_PID]
    mov [rbx+PROC_STATUS], rax
    mov rax, [rbp+f_late]
    done

# rdi: fd, rsi: list of bytes: adds what can be read now → no at the end of it
fn drain
    mov r12, rdi
    mov rbx, rsi
    mov rax, [rbx+VEC_CAP]
    sub rax, [rbx+VEC_LEN]
    cmp rax, 0x10001
    jae 1f
    # room for more
    mov r13, [rbx+VEC_CAP]
    lea r13, [r13+r13+0x20000]
    inv alloc, r13
    mov r14, rax
    mov rdi, rax
    mov rsi, [rbx+VEC_AT]
    mov rcx, [rbx+VEC_LEN]
    rep movsb
    mov [rbx+VEC_AT], r14
    mov [rbx+VEC_CAP], r13
1:  mov rsi, [rbx+VEC_AT]
    add rsi, [rbx+VEC_LEN]
    inv sys_read, r12, , 0x10000
    cmp rax, -4
    je 1b
    cmp rax, -11
    je 2f
    test rax, rax
    jle 3f
    add [rbx+VEC_LEN], rax
2:  yes
3:  no

# rdi: words, rsi: how → rax: the program after its end
fn proc_run
    call proc_start
    mov rbx, rax
    inv proc_finish, rbx, -1
    mov rax, rbx
    done
