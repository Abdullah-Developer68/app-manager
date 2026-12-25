# Work that would hold the window up is done by processes of their own. Each has a stretch of memory that both can see, at the same place:
# it builds its answer there and writes a byte into a pipe when there is something new.
.include "macros.inc"

.set REGION, 0x100000000
.set TASKS, 24
.set T_JOB, 0                       # its memory, which begins with a JOB_…; 0: a free place
.set T_PID, 8
.set T_FD, 16
.set T_DONE, 24                     # called when it has ended
.set T_PART, 32                     # called when it says something before that, or 0
.set T_ARG, 40
.set T_BYTES, 64

.section .bss
.balign 8
tasks: .skip TASKS*T_BYTES
.set OLDS, 256
olds: .skip OLDS*8                  # memory that nobody will need once the dialog is closed and nothing is under way
old_count: .skip 8

# rdi: what it does: called with rsi in rdi, answers with its result or 0; rdx: called in this process at its end with the JOB_… in rdi and
# rsi as it was; rcx: the same for news before that, or 0 → rax: its JOB_…, or 0
fn start_task, 4
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    mov ebx, offset tasks
1:  cmp qword ptr [rbx+T_JOB], 0
    je 2f
    add rbx, T_BYTES
    cmp rbx, offset tasks+TASKS*T_BYTES
    jb 1b
    no
2:  lea rdi, [rbp+v0]
    mov esi, 0x80000                # programs it starts do not get to see it
    call pipe2
    js 9f
    mov rdi, REGION
    call map_shared
    test rax, rax
    js 9f
    mov [rbp+v1], rax
    call fork
    jz 5f
    js 9f
    mov [rbx+T_PID], rax
    mov rax, [rbp+v1]
    mov [rbx+T_JOB], rax
    mov eax, [rbp+v0]
    mov [rbx+T_FD], rax
    mov [rbx+T_DONE], r14
    mov [rbx+T_PART], r15
    mov [rbx+T_ARG], r13
    mov edi, [rbp+v0+4]
    call sys_close
    mov rax, [rbp+v1]
    test rax, rax
    done
9:  no
5:  # ---- the other process ----
    mov rbx, [rbp+v1]
    lea rax, [rbx+JOB_BYTES]
    mov [heap_at], rax
    mov rcx, REGION
    add rcx, rbx
    mov [heap_end], rcx
    mov [job], rbx
    mov eax, [rbp+v0+4]
    mov [rbx+JOB_PIPE], rax
    mov edi, [rbp+v0]
    call sys_close
    mov qword ptr [error], 0
    mov qword ptr [error+8], 0
    mov qword ptr [failure], FAILED
    mov qword ptr [count_of], 0
    mov qword ptr [count_done], 0
    mov rdi, r13
    call r12
    mov [rbx+JOB_RESULT], rax
    xor ecx, ecx
    test rax, rax
    setnz cl
    mov [rbx+JOB_OK], rcx
    inv dup, [error], [error+8]
    ststr rbx+JOB_ERROR, rax, rdx
    mov rax, [failure]
    mov [rbx+JOB_FAILURE], rax
    mov qword ptr [rbx+JOB_DONE], 1
    call notify
    xor edi, edi
    call exit

# rdi: a list of pollfds: adds the pipes → rax: behind the last one
leaf tasks_poll
    mov rax, rdi
    mov ecx, offset tasks
1:  cmp qword ptr [rcx+T_JOB], 0
    je 2f
    mov rdx, [rcx+T_FD]
    mov [rax], edx
    mov dword ptr [rax+4], 1
    add rax, 8
2:  add rcx, T_BYTES
    cmp rcx, offset tasks+TASKS*T_BYTES
    jb 1b
    ret
# edi: a pipe that has something to say
fn task_event, 10
    mov r12d, edi
    mov ebx, offset tasks
1:  cmp qword ptr [rbx+T_JOB], 0
    je 2f
    cmp [rbx+T_FD], r12
    je 3f
2:  add rbx, T_BYTES
    cmp rbx, offset tasks+TASKS*T_BYTES
    jb 1b
    done
3:  mov edi, r12d
    lea rsi, [rbp+v9]
    mov edx, 64
    call sys_read
    mov r13, [rbx+T_JOB]
    mov r14, [rbx+T_ARG]
    test rax, rax
    jg 4f
    # it is gone; did it say so?
    cmp qword ptr [r13+JOB_DONE], 0
    jne 5f
    mov qword ptr [r13+JOB_OK], 0
    mov qword ptr [r13+JOB_RESULT], 0
    mov qword ptr [r13+JOB_FAILURE], FAILED
    lit rax, rdx, "It ended before it was done."
    ststr r13+JOB_ERROR, rax, rdx
    jmp 5f
4:  cmp qword ptr [r13+JOB_DONE], 0
    jne 5f
    mov rax, [rbx+T_PART]
    test rax, rax
    jz 9f
    mov rdi, r13
    mov rsi, r14
    call rax
    done
5:  mov r15, [rbx+T_DONE]
    mov qword ptr [rbx+T_JOB], 0
    mov edi, r12d
    call sys_close
    mov rdi, r13
    mov rsi, r14
    call r15
9:  done
# rdi: a JOB_…: ends the process that works on it
leaf task_kill
    mov ecx, offset tasks
1:  cmp [rcx+T_JOB], rdi
    je 2f
    add rcx, T_BYTES
    cmp rcx, offset tasks+TASKS*T_BYTES
    jb 1b
    ret
2:  mov rdi, [rcx+T_PID]
    mov esi, 9
    jmp kill
# Processes that have ended are kept by the kernel until somebody asks about them.
leaf reap
1:  mov rdi, -1
    xor esi, esi
    mov edx, 1
    xor r10d, r10d
    sys 61
    test rax, rax
    jg 1b
    ret

# rdi: the memory of a task that ended: gives it back at once
leaf region_free
    test rdi, rdi
    jz 1f
    mov rsi, REGION
    jmp unmap
1:  ret
# The same once nothing can need it any more
leaf region_later
    test rdi, rdi
    jz 1f
    mov rax, [old_count]
    cmp eax, OLDS
    jae 1f                          # (it stays, then)
    mov [olds+rax*8], rdi
    inc qword ptr [old_count]
1:  ret
fn regions_free
    mov rax, [dialog_open]
    or rax, [work_count]
    jnz 9f
1:  mov rax, [old_count]
    test rax, rax
    jz 9f
    dec rax
    mov [old_count], rax
    mov rdi, [olds+rax*8]
    call region_free
    jmp 1b
9:  done
# The window closes: nobody waits for what is still being looked for
fn kill_tasks
    mov ebx, offset tasks
1:  cmp qword ptr [rbx+T_JOB], 0
    je 2f
    inv kill, [rbx+T_PID], 9
2:  add rbx, T_BYTES
    cmp rbx, offset tasks+TASKS*T_BYTES
    jb 1b
    done
