# Runs the package managers: their progress, their endings in words, and how to stop one.
.include "macros.inc"

.section .bss
.balign 8
.globl job, failure, count_of, count_done
job: .skip 8                        # the job this process does, 0 when nobody watches
failure: .skip 8
count_of: .skip 8                   # not 0: every step is one of so many
count_done: .skip 8

.section .rodata
.globl helper_path
helper_path: .asciz "/usr/libexec/app-manager-asm-helper"
.set HELPER_LEN, . - helper_path - 1
stop_line: .ascii "stop\n"

# ---- telling the window ----
leaf notify
    mov rcx, [job]
    test rcx, rcx
    jz 1f
    push 0
    mov rsi, rsp
    mov rdi, [rcx+JOB_PIPE]
    mov edx, 1
    call sys_write
    pop rcx
1:  ret
# rdi, rsi: what it is at, rdx: whether it can be broken off here without leaving something half done
fn step
    mov r12, rdx
    call dup
    mov rcx, [job]
    test rcx, rcx
    jz 9f
    mov [rcx+JOB_STEP+8], rdx
    mov [rcx+JOB_STEP], rax
    mov [rcx+JOB_CANSTOP], r12
    mov qword ptr [rcx+JOB_PERCENT], -1
    cmp qword ptr [count_of], 0
    je 1f
    # each step is one of a number that is known
    mov eax, 1000
    mul qword ptr [count_done]
    div qword ptr [count_of]
    mov edx, 990
    cmp rax, rdx
    cmova rax, rdx
    mov rcx, [job]
    mov [rcx+JOB_PERCENT], rax
1:  call notify
9:  inc qword ptr [count_done]
    done
# rdi: tenths of a percent
leaf percent
    mov rcx, [job]
    test rcx, rcx
    jz 1f
    mov [rcx+JOB_PERCENT], rdi
    jmp notify
1:  ret
# → yes if the user wants it to stop
leaf stop_asked
    mov rcx, [job]
    xor eax, eax
    test rcx, rcx
    jz 1f
    mov rax, [rcx+JOB_STOP]
1:  test rax, rax
    ret

# rdi, rsi: why it failed
leaf set_failed
    mov qword ptr [failure], FAILED
    ststr error, rdi, rsi
    ret

# Begins a command for the root helper, behind the password prompt → no if it is not installed
fn helper_begin
    inv exists, "offset helper_path", HELPER_LEN
    jyes 1f
    failed_ "App Manager’s helper is not installed. Install the .deb package to do this."
1:  call argv_begin
    arg_lit "pkexec"
    mov edi, offset helper_path
    mov esi, HELPER_LEN
    call argv_add
    yes

# rdi: words of a command, rsi: 1 for the helper, which is told when it should stop; others are ended at once → yes if it did its work,
# no with `failure` and `error`
fn run_command, 12
    .set r_name, v0
    .set r_help, v2
    .set r_seen, v3                 # read up to here
    .set r_told, v4
    .set r_last, v5                 # its last line that was no progress
    .set r_fds, v8
    .set r_out, v9
    .set r_err, v10
    mov r12, rdi
    mov [rbp+r_help], rsi
    mov rdi, [r12]
    call len0
    mov rdi, [r12]
    ststr rbp+r_name-8, rdi, rax
    mov qword ptr [rbp+r_seen], 0
    mov qword ptr [rbp+r_told], 0
    mov qword ptr [rbp+r_last], 0
    mov qword ptr [rbp+r_last+8], 0
    # (in a group of its own, Ctrl+C in the terminal the app was started from does not reach it)
    mov esi, P_CUTF8|P_GROUP
    cmp qword ptr [rbp+r_help], 0
    je 1f
    or esi, P_IN
1:  inv proc_start, r12
    mov rbx, rax
    mov edi, 1
    call vec_new
    mov [rbp+r_out], rax
    mov edi, 1
    call vec_new
    mov [rbp+r_err], rax
2:  call stop_asked
    jno 3f
    cmp qword ptr [rbp+r_told], 0
    jne 3f
    mov qword ptr [rbp+r_told], 1
    cmp qword ptr [rbp+r_help], 0
    je 21f
    # The helper runs as root, where a signal from here does not reach, and knows better than we do whether it can stop.
    inv sys_write, [rbx+PROC_INFD], "offset stop_line", 5
    jmp 3f
21: inv kill, [rbx+PROC_PID], 9
3:  mov rax, [rbx+PROC_OUTFD]
    mov [rbp+r_fds], eax
    mov dword ptr [rbp+r_fds+4], 1
    mov rax, [rbx+PROC_ERRFD]
    mov [rbp+r_fds+8], eax
    mov dword ptr [rbp+r_fds+12], 1
    cmp qword ptr [rbx+PROC_OUTFD], -1
    jne 31f
    cmp qword ptr [rbx+PROC_ERRFD], -1
    je 7f
31: lea rdi, [rbp+r_fds]
    inv poll, , 2, 100
    test rax, rax
    jle 2b
    cmp word ptr [rbp+r_fds+6], 0
    je 5f
    inv drain, [rbx+PROC_OUTFD], [rbp+r_out]
    mov r13, rax
    jnz 4f
    inv sys_close, [rbx+PROC_OUTFD]
    mov qword ptr [rbx+PROC_OUTFD], -1
4:  # whole lines, and at the end what is left
    mov rcx, [rbp+r_out]
    mov r14, [rcx+VEC_AT]
    mov rsi, [rcx+VEC_LEN]
    add r14, [rbp+r_seen]
    sub rsi, [rbp+r_seen]
    jz 5f
    inv find_byte, r14, , 10
    cmp rax, -1
    jne 41f
    test r13, r13
    jnz 5f
    mov rcx, [rbp+r_out]
    mov rax, [rcx+VEC_LEN]
    sub rax, [rbp+r_seen]
    dec qword ptr [rbp+r_seen]
41: mov r15, rax
    lea rcx, [rax+1]
    add [rbp+r_seen], rcx
    inv progress_in, r14, r15
    jyes 4b
    inv trim, r14, r15
    test rdx, rdx
    jz 4b
    inv dup, r14, r15
    ststr rbp+r_last, rax, rdx
    jmp 4b
5:  cmp word ptr [rbp+r_fds+14], 0
    je 2b
    inv drain, [rbx+PROC_ERRFD], [rbp+r_err]
    jnz 2b
    inv sys_close, [rbx+PROC_ERRFD]
    mov qword ptr [rbx+PROC_ERRFD], -1
    jmp 2b
7:  cmp qword ptr [rbx+PROC_INFD], -1
    je 71f
    inv sys_close, [rbx+PROC_INFD]
71: inv wait_for, [rbx+PROC_PID]
    mov r13, rax
    test r13, r13
    jnz 8f
    yes
8:  call stop_asked
    jno 81f
    mov qword ptr [failure], STOPPED
    no
81: mov rcx, [rbp+r_err]
    inv trim, [rcx+VEC_AT], [rcx+VEC_LEN]
    test rdx, rdx
    jnz 82f
    ldstr rax, rdx, rbp+r_last
82: mov rcx, rax
    mov r8, rdx
    inv explain, [rbp+r_name-8], [rbp+r_name], r13
    no

# `pmstatus:vlc:40.0:Removing vlc (amd64)` and `dlstatus:2:12.5:Retrieving file 2 of 9` from apt, `Updating org.gnome.Platform` from
# Flatpak, and the phases of the helper. rdi, rsi: a line → yes if it is about the progress, which is passed on
strs phases, "phase:refresh", "Asking for the newest versions", "phase:download", "Downloading", "phase:install", "Installing", "phase:snaps", "Updating snaps"
strs flatpak_verbs, "Updating", "Installing", "Uninstalling"
fn progress_in, 4
    mov r12, rdi
    mov r13, rsi
    if_starts r12, r13, "pmstatus:", 1f
    if_starts r12, r13, "dlstatus:", 1f
    mov ebx, offset phases
    xor r14d, r14d
2:  cmp qword ptr [rbx], 0
    je 4f
    inv str_eq, r12, r13, [rbx], [rbx+8]
    jyes 3f
    add rbx, 32
    inc r14
    jmp 2b
3:  # the first two can be broken off
    xor edx, edx
    cmp r14, 2
    setb dl
    inv step, [rbx+16], [rbx+24]
    yes
1:  # the number is the third part
    lea rdi, [rbp+v3]
    inv cursor_init, , r12, r13
    lea rdi, [rbp+v3]
    mov dl, ':'
    call next_part
    lea rdi, [rbp+v3]
    mov dl, ':'
    call next_part
    jno 9f
    lea rdi, [rbp+v3]
    mov dl, ':'
    call next_part
    jno 9f
    inv parse_decimal, rax, rdx
    jno 9f
    mulsd xmm0, [ten]
    cvtsd2si rdi, xmm0
    call percent
    yes
4:  inv trim, r12, r13
    mov r12, rax
    mov r13, rdx
    inv find_byte, r12, r13, 32
    cmp rax, -1
    je 9f
    mov r14, rax
    inv in_table, r12, r14, "offset flatpak_verbs"
    jno 9f
    lea rbx, [r12+r14+1]            # what
    mov r15, r13
    sub r15, r14
    dec r15
    inv find_byte, rbx, r15, 32
    cmp rax, -1
    jne 9f
    inv find_byte, rbx, r15, '.'
    cmp rax, -1
    je 9f
    # `app/org.example.App/x86_64/stable`: the part with a point in it
    lea rdi, [rbp+v3]
    inv cursor_init, , rbx, r15
5:  lea rdi, [rbp+v3]
    mov dl, '/'
    call next_part
    jno 9f
    mov rbx, rax
    mov r15, rdx
    inv find_byte, rbx, r15, '.'
    cmp rax, -1
    je 5b
    call sb_begin
    lea rsi, [r14+1]
    inv sb_str, r12
    inv sb_str, rbx, r15
    call sb_end
    inv step, rax, rdx, 1
    yes
9:  no
.section .rodata
.balign 8
ten: .double 10

strs offline_words, "resolve host", "could not resolve", "failure resolving", "no such host", "could not connect", "network is unreachable", "failed to fetch"
strs refused_words, "not authorized", "not allowed for user", "access denied", "authentication cancel", "request dismissed", "cancelled"
strs lock_words, "could not get lock", "dpkg frontend lock"

# rdi, rsi: text, rdx: table → yes if one of these words is in it
fn has_word
    mov r12, rdi
    mov r13, rsi
    mov rbx, rdx
1:  cmp qword ptr [rbx], 0
    je 9f
    inv str_has, r12, r13, [rbx], [rbx+8]
    jyes 8f
    add rbx, 16
    jmp 1b
8:  yes
9:  no
# rdi, rsi: what a program said (lower case) → yes if it could not reach the internet
leaf offline
    mov edx, offset offline_words
    jmp has_word

# rdi, rsi: program, rdx: how it ended, rcx, r8: what it said: sets `failure` and `error`
fn explain, 8
    mov [rbp+v0], rdi
    mov [rbp+v1], rsi
    mov r14, rdx
    mov r12, rcx
    mov r13, r8
    inv lower, r12, r13
    mov rbx, rax
    mov r15, rdx
    cmp r14, 127
    jne 1f
    test r13, r13
    jnz 1f
    call sb_begin
    inv sb_str, [rbp+v0], [rbp+v1]
    say_ " could not be started."
    call sb_end
    inv set_failed, rax, rdx
    done
1:  cmp r14, 126
    jne 2f
    if_is [rbp+v0], [rbp+v1], "pkexec", 3f
2:  inv has_word, rbx, r15, "offset refused_words"
    jno 4f
3:  mov qword ptr [failure], NOT_ALLOWED
    done
4:  inv has_word, rbx, r15, "offset lock_words"
    jno 5f
    failed_ "Another program is installing or removing software. Try again when it is done."
5:  inv offline, rbx, r15
    jno 6f
    call sb_begin
    say_ "The download"
    # apt names each file. When all are from one place, it may just as well be that place.
    inv one_host, r12, r13
    test rdx, rdx
    jz 51f
    mov rbx, rax
    mov r15, rdx
    say_ " from "
    inv sb_str, rbx, r15
51: say_ " failed. Check the internet connection and try again."
    call sb_end
    inv set_failed, rax, rdx
    done
6:  if_has rbx, r15, "has running apps", 7f
    inv last_word, r12, r13
    inv set_failed, rax, rdx
    done
7:  failed_ "It is open. Close it and try again."

# rdi, rsi: what a program said → rax, rdx: the last line with something to say; apt and flatpak both put the reason there
strs error_leads, "E: ", "error: ", "Error: "
fn last_word, 4
    mov rdx, rsi
    mov rsi, rdi
    lea rdi, [rbp+v3]
    call cursor_init
    lit r12, r13, "It gave no reason."
1:  lea rdi, [rbp+v3]
    call next_line
    jno 2f
    inv trim, rax, rdx
    test rdx, rdx
    jz 1b
    mov r12, rax
    mov r13, rdx
    jmp 1b
2:  mov ebx, offset error_leads
3:  cmp qword ptr [rbx], 0
    je 9f
    inv str_starts, r12, r13, [rbx], [rbx+8]
    jno 4f
    add r12, [rbx+8]
    sub r13, [rbx+8]
    jmp 3b
4:  add rbx, 16
    jmp 3b
9:  mov rax, r12
    mov rdx, r13
    done

# rdi, rsi: what apt said → rax, rdx: the only place it could not fetch from, or an empty string
fn one_host, 4
    mov r12, rdi
    lea r13, [rdi+rsi]
    xor r14d, r14d
    xor r15d, r15d
1:  mov rsi, r13
    sub rsi, r12
    lit rdx, rcx, "Failed to fetch "
    inv str_find, r12
    cmp rax, -1
    je 8f
    lea r12, [r12+rax+16]
    # `http://host/…`: what is between the second and the third stroke
    mov rsi, r13
    sub rsi, r12
    lea rdi, [rbp+v3]
    mov rdx, rsi
    inv cursor_init, , r12
    lea rdi, [rbp+v3]
    mov dl, '/'
    call next_part
    lea rdi, [rbp+v3]
    mov dl, '/'
    call next_part
    lea rdi, [rbp+v3]
    mov dl, '/'
    call next_part
    jno 1b
    test r15, r15
    jz 2f
    mov rcx, rdx
    mov rbx, rax
    inv str_eq, r14, r15, rbx
    jyes 1b
    xor r15d, r15d
    jmp 8f
2:  mov r14, rax
    mov r15, rdx
    jmp 1b
8:  mov rax, r14
    mov rdx, r15
    done
