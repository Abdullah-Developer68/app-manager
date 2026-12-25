# Snaps, asked from snapd over its socket: the `snap` command prints neither sizes nor types.
.include "macros.inc"
.set J_TEXT, 24
.set J_FIRST, 40
.set J_NEXT, 48

.section .rodata
snap_socket: .asciz "/run/snapd.socket"
.set SOCKET_LEN, . - snap_socket - 1

# rdi: map of applications: adds the snaps
fn snap_list
    mov r15, rdi
    # Everything snapd does goes into this file, which only it may read. Asking it takes longer than all else about the list.
    call state_begin
    lit rdi, rsi, "/var/lib/snapd/state.json"
    call state_file
    call sb_end
    mov r12, rax
    mov r13, rdx
    inv exists, "offset snap_socket", SOCKET_LEN
    jno 1f
    lit rdi, rsi, "snap-list"
    inv kept_read, , , r12, r13
    jnz 2f
1:  lit rdi, rsi, "/v2/snaps"
    call snap_answer
    jz 9f
    mov rbx, rax
    mov r14, rdx
    lit rdi, rsi, "snap-list"
    inv kept_write, , , r12, r13, rbx, r14
    mov rax, rbx
    mov rdx, r14
2:  inv snap_results, rax, rdx
    mov rbx, rax
3:  test rbx, rbx
    jz 9f
    inv snap_app, rbx, r15
    mov rbx, [rbx+J_NEXT]
    jmp 3b
9:  done

# rdi, rsi: what snapd answered → rax: the first of its snaps, or 0
fn snap_results
    call json_parse
    jz 1f
    mov rbx, rax
    lit rsi, rdx, "result"
    inv json_get, rbx
    jz 1f
    mov rax, [rax+J_FIRST]
    test rax, rax
    done
1:  no

# rdi, rsi: what to ask for → rax, rdx: the JSON snapd answers with; or 0 and an `error`
fn snap_answer, 20
    .set a_fd, v0
    .set a_text, v4                 # a list of bytes
    .set a_time, v6
    .set a_addr, v19
    mov r12, rdi
    mov r13, rsi
    mov edi, 1                      # AF_UNIX
    mov esi, 0x80001                # stream, closed on exec
    xor edx, edx
    sys 41
    test rax, rax
    js 80f
    mov [rbp+a_fd], rax
    mov word ptr [rbp+a_addr], 1
    lea rdi, [rbp+a_addr+2]
    mov esi, offset snap_socket
    mov ecx, SOCKET_LEN+1
    rep movsb
    mov rdi, [rbp+a_fd]
    lea rsi, [rbp+a_addr]
    mov edx, SOCKET_LEN+3
    sys 42
    test rax, rax
    js 81f
    # (the store may have to be asked first)
    mov qword ptr [rbp+a_time], 40
    if_is r12, r13, "/v2/snaps", 1f
    jmp 2f
1:  mov qword ptr [rbp+a_time], 10
2:  mov qword ptr [rbp+a_time+8], 0
    mov rdi, [rbp+a_fd]
    mov esi, 1
    mov edx, 20                     # SO_RCVTIMEO
    lea r10, [rbp+a_time]
    mov r8d, 16
    sys 54
    # HTTP/1.0: the reply comes in one piece and ends with the connection
    call sb_begin
    say_ "GET "
    inv sb_str, r12, r13
    say_ " HTTP/1.0\r\nHost: localhost\r\n\r\n"
    call sb_end
    mov rsi, rax
    inv write_all, [rbp+a_fd]
    jno 81f
    lea rdi, [rbp+a_text]
    inv vec_init, , 1
3:  lea rsi, [rbp+a_text]
    inv drain, [rbp+a_fd]
    jnz 3b
    inv sys_close, [rbp+a_fd]
    mov r12, [rbp+a_text+VEC_AT]
    mov r13, [rbp+a_text+VEC_LEN]
    lit rdx, rcx, "\r\n\r\n"
    inv str_find, r12, r13
    cmp rax, -1
    je 80f
    lea rbx, [r12+rax+4]
    mov r14, r13
    sub r14, rax
    sub r14, 4
    # `HTTP/1.0 200 OK`
    if_starts r12, r13, "HTTP/1.0 200", 4f
    if_starts r12, r13, "HTTP/1.1 200", 4f
    # `{"type":"error","result":{"message":"…"}}`
    inv json_parse, rbx, r14
    jz 80f
    lit rsi, rdx, "result"
    inv json_get, rax
    jz 80f
    lit rsi, rdx, "message"
    inv json_get_text, rax
    test rdx, rdx
    jz 80f
    ststr error, rax, rdx
    no
4:  mov rax, rbx
    mov rdx, r14
    test rax, rax
    done
81: inv sys_close, [rbp+a_fd]
80: fail_ "snapd does not answer"

# rdi: what snapd says about one, rsi: map: adds it if it is an application
fn snap_app, 4
    mov r12, rdi
    mov r15, rsi
    lit rsi, rdx, "type"
    inv json_get_text, r12
    mov r13, rax
    mov r14, rdx
    if_is r13, r14, "app", 1f
    jmp 9f
1:  lit rsi, rdx, "apps"
    inv json_get, r12
    jz 9f
    mov rax, [rax+J_FIRST]
    test rax, rax
    jz 9f
    mov [rbp+v0], rax
    lit rsi, rdx, "name"
    inv json_get_text, r12
    mov r13, rax
    mov r14, rdx
    # Runtimes other snaps stand on have no command or launcher of their own, except mesa's internal one.
    if_starts r13, r14, "mesa-", 9f
    lit rdi, rsi, "snap:"
    inv concat, , , r13, r14
    inv new_app, r15, rax, rdx, SNAP
    mov rbx, rax
    ststr rbx+APP_IDENT, r13, r14
    ststr rbx+APP_NAME, r13, r14
    lea rdi, [rbx+APP_TOKENS]
    inv vec_push_str, , r13, r14
    lit rdi, rsi, "/snap"
    inv join, , , r13, r14
    mov rsi, rax
    lea rdi, [rbx+APP_PROGRAMS]
    call vec_push_str
    lit rsi, rdx, "title"
    inv json_get_text, r12
    test rdx, rdx
    jz 2f
    ststr rbx+APP_NAME, rax, rdx
2:  lit rsi, rdx, "summary"
    inv json_get_text, r12
    ststr rbx+APP_SUMMARY, rax, rdx
    lit rsi, rdx, "version"
    inv json_get_text, r12
    ststr rbx+APP_VERSION, rax, rdx
    lit rsi, rdx, "installed-size"
    inv json_get_text, r12
    inv parse_num, rax, rdx
    mov [rbx+APP_SIZE], rax
    lit rsi, rdx, "install-date"
    inv json_get_text, r12
    inv parse_date, rax, rdx
    mov [rbx+APP_CHANGED], rax
    mov r13, [rbp+v0]
3:  lit rsi, rdx, "desktop-file"
    inv json_get_text, r13
    test rdx, rdx
    jz 4f
    mov rsi, rax
    lea rdi, [rbx+APP_LAUNCHERS]
    call vec_push_str
    lit rsi, rdx, "name"
    inv json_get_text, r13
    mov rsi, rax
    lea rdi, [rbx+APP_TOKENS]
    call vec_push_str
4:  mov r13, [r13+J_NEXT]
    test r13, r13
    jnz 3b
    cmp qword ptr [rbx+APP_LAUNCHERS+VEC_LEN], 0
    jne 9f
    mov qword ptr [rbx+APP_CLI], 1
9:  done

# rdi, rsi: `2026-10-30T17:51:52.1+05:00` → rax: seconds since 1970, or -1
fn parse_date
    mov r12, rdi
    mov r13, rsi
    cmp r13, 19
    jb 9f
    inv parse_num, r12, 4
    jno 9f
    mov rbx, rax                    # year
    lea rdi, [r12+5]
    inv parse_num, , 2
    jno 9f
    mov r14, rax                    # month
    lea rdi, [r12+8]
    inv parse_num, , 2
    jno 9f
    mov r15, rax                    # day
    # days since 1970, by Howard Hinnant's civil-calendar formula
    cmp r14, 2
    ja 1f
    dec rbx
    add r14, 12
1:  sub r14, 3
    imul rax, r14, 153
    add rax, 2
    xor edx, edx
    mov ecx, 5
    div rcx
    add r15, rax
    mov rax, rbx
    xor edx, edx
    mov ecx, 400
    div rcx                         # rax: spans of 400 years, rdx: year in it
    imul rax, rax, 146097
    add r15, rax
    imul rax, rdx, 365
    add r15, rax
    mov rax, rdx
    shr rax, 2
    add r15, rax
    mov rax, rdx
    xor edx, edx
    mov ecx, 100
    div rcx
    sub r15, rax
    sub r15, 719469
    imul r15, r15, 86400
    lea rdi, [r12+11]
    inv parse_num, , 2
    jno 9f
    imul rax, rax, 3600
    add r15, rax
    lea rdi, [r12+14]
    inv parse_num, , 2
    jno 9f
    imul rax, rax, 60
    add r15, rax
    lea rdi, [r12+17]
    inv parse_num, , 2
    jno 9f
    add r15, rax
    # the zone
    lea rbx, [r12+19]
    add r12, r13
2:  lea rax, [rbx+6]
    cmp rax, r12
    ja 8f
    movzx eax, byte ptr [rbx]
    cmp al, '+'
    je 3f
    cmp al, '-'
    je 3f
    cmp al, 'Z'
    je 8f
    inc rbx
    jmp 2b
3:  mov r14d, eax
    lea rdi, [rbx+1]
    inv parse_num, , 2
    imul r13, rax, 3600
    lea rdi, [rbx+4]
    inv parse_num, , 2
    imul rax, rax, 60
    add r13, rax
    cmp r14b, '+'
    je 4f
    neg r13
4:  sub r15, r13
8:  mov rax, r15
    done
9:  mov rax, -1
    done

# rdi, rsi: name of a snap → rax, rdx: its version, or 0 if it is not installed
fn snap_version
    mov r12, rdi
    mov r13, rsi
    lit rdi, rsi, "/v2/snaps"
    call snap_answer
    jz 9f
    inv snap_results, rax, rdx
    mov rbx, rax
1:  test rbx, rbx
    jz 9f
    lit rsi, rdx, "name"
    inv json_get_text, rbx
    mov rcx, rdx
    mov rdi, rax
    inv str_eq, , rcx, r12, r13
    jyes 2f
    mov rbx, [rbx+J_NEXT]
    jmp 1b
2:  lit rsi, rdx, "version"
    inv json_get_text, rbx
    test rax, rax
    done
9:  no
