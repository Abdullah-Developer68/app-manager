# Flatpak applications, as the `flatpak` command reports them.
.include "macros.inc"

.section .bss
.balign 8
.globl user_root
user_root: .skip 16                 # where the user's own ones are

.section .rodata
n_user_dir: .asciz "FLATPAK_USER_DIR"

# Finds out where the user's own ones are
fn flatpak_root
    mov edi, offset n_user_dir
    call getenv
    test rax, rax
    jnz 1f
    lit rdx, rcx, ".local/share/flatpak"
    inv join, [home], [home+8]
1:  ststr user_root, rax, rdx
    done

# rdi: map of applications: adds the Flatpaks
fn flatpak_list, 10
    .set l_text, v0
    .set l_cur, v3
    mov r15, rdi
    # Flatpak touches `.changed` after everything it installs, updates or removes, for others to notice.
    call state_begin
    lit rdi, rsi, "/var/lib/flatpak/.changed"
    call state_file
    lit rdi, rsi, "/var/lib/flatpak/app"
    call state_file
    lit rdx, rcx, ".changed"
    inv join, [user_root], [user_root+8]
    inv state_file, rax, rdx
    lit rdx, rcx, "app"
    inv join, [user_root], [user_root+8]
    inv state_file, rax, rdx
    lit rdi, rsi, "/usr/bin/flatpak"
    call state_file
    call sb_end
    mov r12, rax
    mov r13, rdx
    # (an administrator may have added installations elsewhere)
    lit rdi, rsi, "/etc/flatpak/installations.d"
    call exists
    mov r14, rax
    jnz 2f
    lit rdi, rsi, "flatpak-list"
    inv kept_read, , , r12, r13
    jnz 3f
2:  call argv_begin
    arg_lit "flatpak"
    arg_lit "list"
    arg_lit "--app"
    arg_lit "--columns=application,name,version,size,installation,branch,description"
    call argv_end
    inv proc_run, rax, P_CUTF8
    mov rbx, rax
    ldstr rax, rdx, rbx+PROC_OUT
    cmp qword ptr [rbx+PROC_STATUS], 0
    jne 3f
    test r14, r14
    jnz 3f
    mov r8, rax
    mov r9, rdx
    lit rdi, rsi, "flatpak-list"
    inv kept_write, , , r12, r13
    ldstr rax, rdx, rbx+PROC_OUT
3:  lea rdi, [rbp+l_cur]
    inv cursor_init, , rax
4:  lea rdi, [rbp+l_cur]
    call next_line
    jno 9f
    inv flatpak_line, rax, rdx, r15
    jmp 4b
9:  done

# rdi, rsi: a line, rdx: map
fn flatpak_line, 20
    .set f_name, v4
    .set f_version, v6
    .set f_size, v8
    .set f_inst, v10
    .set f_branch, v12
    .set f_about, v14
    .set f_cur, v2
    .set f_root, v16
    mov r15, rdx
    mov rdx, rsi
    mov rsi, rdi
    lea rdi, [rbp+f_cur]
    call cursor_init
    call 70f
    mov r12, rax
    mov r13, rdx
    inv find_byte, r12, r13, '.'
    cmp rax, -1
    je 9f
    call 70f
    ststr rbp+f_name, rax, rdx
    call 70f
    ststr rbp+f_version, rax, rdx
    call 70f
    ststr rbp+f_size, rax, rdx
    call 70f
    ststr rbp+f_inst, rax, rdx
    call 70f
    ststr rbp+f_branch, rax, rdx
    call 70f
    ststr rbp+f_about, rax, rdx

    call sb_begin
    say_ "flatpak:"
    say_str [rbp+f_inst], [rbp+f_inst+8]
    mov dil, ':'
    call sb_char
    inv sb_str, r12, r13
    mov dil, ':'
    call sb_char
    say_str [rbp+f_branch], [rbp+f_branch+8]
    call sb_end
    inv new_app, r15, rax, rdx, FLATPAK
    mov rbx, rax
    ststr rbx+APP_IDENT, r12, r13
    ststr rbx+APP_NAME, r12, r13
    ldstr rax, rdx, rbp+f_name
    test rdx, rdx
    jz 1f
    ststr rbx+APP_NAME, rax, rdx
1:  ldstr rax, rdx, rbp+f_version
    ststr rbx+APP_VERSION, rax, rdx
    ldstr rax, rdx, rbp+f_about
    ststr rbx+APP_SUMMARY, rax, rdx
    ldstr rax, rdx, rbp+f_branch
    ststr rbx+APP_BRANCH, rax, rdx
    inv parse_size, [rbp+f_size], [rbp+f_size+8]
    mov [rbx+APP_SIZE], rax
    lea rdi, [rbx+APP_TOKENS]
    inv vec_push_str, , r12, r13
    ldstr rax, rdx, user_root
    ststr rbp+f_root, rax, rdx
    if_is [rbp+f_inst], [rbp+f_inst+8], "user", 2f
    mov qword ptr [rbx+APP_SYSTEM], 1
    lit rax, rdx, "/var/lib/flatpak"
    ststr rbp+f_root, rax, rdx
    if_is [rbp+f_inst], [rbp+f_inst+8], "system", 2f
    # A named installation other than these two is set up by an administrator.
    call sb_begin
    say_ "It is in the “"
    say_str [rbp+f_inst], [rbp+f_inst+8]
    say_ "” Flatpak installation."
    call sb_end
    ststr rbx+APP_LOCKED, rax, rdx
2:  # when: the build in use is a folder of its own
    call sb_begin
    say_str [rbp+f_root], [rbp+f_root+8]
    say_ "/app/"
    inv sb_str, r12, r13
    call sb_len
    mov r14, rax
    say_ "/current/active/metadata"
    call sb_end
    mov r12, rax
    inv realpath, r12, rdx
    test rax, rax
    jz 3f
    inv path_parent, rax, rdx
    inv mtime, rax, rdx
    jmp 4f
3:  inv mtime, r12, r14
4:  mov [rbx+APP_CHANGED], rax
9:  done
70: lea rdi, [rbp+f_cur]
    mov dl, 9
    call next_part
    jnz 71f
    xor edx, edx
71: mov rdi, rax
    mov rsi, rdx
    jmp trim

# rdi, rsi: `444.3 MB` (with a no-break space) → rax: bytes, or -1
strs size_units, "bytes", "byte", "B", "kB", "MB", "GB", "TB"
.section .rodata
.balign 8
size_scales: .double 1, 1, 1, 1e3, 1e6, 1e9, 1e12
fn parse_size
    mov r12, rdi
    mov r13, rsi
    xor ebx, ebx
1:  cmp rbx, r13
    jae 9f
    movzx eax, byte ptr [r12+rbx]
    cmp al, '.'
    je 2f
    sub eax, '0'
    cmp eax, 10
    jae 3f
2:  inc rbx
    jmp 1b
3:  lea r14, [r12+rbx]
    mov r15, r13
    sub r15, rbx
    cmp r15, 2
    jb 4f
    cmp word ptr [r14], 0xa0c2
    jne 4f
    add r14, 2
    sub r15, 2
4:  inv trim, r14, r15
    mov r14, rax
    mov r15, rdx
    xor r13d, r13d
5:  mov rax, r13
    shl rax, 4
    cmp qword ptr [size_units+rax], 0
    je 9f
    inv str_eq, r14, r15, [size_units+rax], [size_units+rax+8]
    jyes 6f
    inc r13
    jmp 5b
6:  inv parse_decimal, r12, rbx
    jno 9f
    mulsd xmm0, [size_scales+r13*8]
    cvttsd2si rax, xmm0
    done
9:  mov rax, -1
    done

# rdi: application, rsi, rdx: more to ask → rax: `flatpak info … ID BRANCH`, after its end
fn flatpak_info
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call argv_begin
    arg_lit "flatpak"
    arg_lit "info"
    test r13, r13
    jz 1f
    arg_str r12, r13
1:  cmp qword ptr [rbx+APP_SYSTEM], 0
    je 2f
    arg_lit "--system"
    jmp 3f
2:  arg_lit "--user"
3:  arg_str [rbx+APP_IDENT], [rbx+APP_IDENT+8]
    arg_str [rbx+APP_BRANCH], [rbx+APP_BRANCH+8]
    call argv_end
    inv proc_run, rax, 0
    done
# rdi: application → yes if it is installed
fn flatpak_installed
    inv flatpak_info, , 0, 0
    cmp qword ptr [rax+PROC_STATUS], 0
    jne 1f
    yes
1:  no
# rdi: application → rax, rdx: which build of it is installed, or 0
fn flatpak_commit
    lit rsi, rdx, "--show-commit"
    call flatpak_info
    cmp qword ptr [rax+PROC_STATUS], 0
    jne 1f
    inv trim, [rax+PROC_OUT], [rax+PROC_OUT+8]
    test rax, rax
    done
1:  no
