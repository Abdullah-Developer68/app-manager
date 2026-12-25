# The one part of App Manager that runs as root, started by `pkexec` after the user gives their password.
#
#     app-manager-asm-helper delete remove|purge PACKAGE --expect A,B,C [--install D,E] [--launcher PATH]...
#     app-manager-asm-helper delete launchers --launcher PATH...
#     app-manager-asm-helper update [packages] [snaps] [deb:NAME]... [snap:NAME]...
#     app-manager-asm-helper refresh
#
# The first word decides which question polkit asks (see packaging/app-manager-asm.policy); `refresh` only fetches package lists and needs
# no password.
#
# It trusts nothing it is told. A package to delete has to be one the desktop can do without, and apt has to be about to remove exactly the
# packages (and install exactly the replacements) the user saw and agreed to; otherwise it stops before changing anything. An update never
# removes a package, and only touches what is installed already and what that newly needs.
.include "macros.inc"

.section .rodata
# Whatever the caller's variables were, apt must not see them.
h_path: .asciz "PATH=/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
h_lang: .asciz "LC_ALL=C.UTF-8"
h_home: .asciz "HOME=/root"
h_front: .asciz "DEBIAN_FRONTEND=noninteractive"
h_restart: .asciz "NEEDRESTART_SUSPEND=1"
.balign 8
h_env: .quad h_path, h_lang, h_home, h_front, h_restart, 0

.section .bss
.balign 8
h_words: .skip VEC_SIZE             # what it was asked
h_at: .skip 8
h_package: .skip 16
h_expect: .skip 8                   # lists
h_install: .skip 8
h_launchers: .skip 8
h_debs: .skip 8
h_snaps: .skip 8
h_all: .skip 8                      # everything apt has something new for
h_allsnaps: .skip 8
h_stop: .skip 8                     # the window wants it to stop
h_ends: .skip 8                     # it reads no more from there
h_reason: .skip 16                  # the last error among what a program said
h_problems: .skip 8                 # how many went wrong

.section .text.helper_start, "ax", @progbits
.globl helper_start
helper_start:
    mov rbx, rsp
    mov qword ptr [env_at], offset h_env
    call heap_init
    call env_init
    call ignore_pipes
    inv vec_init, "offset h_words", 16
    mov r12, [rbx]
    lea r13, [rbx+16]
1:  dec r12
    jle 2f
    mov rdi, [r13]
    add r13, 8
    call len0
    mov rdx, rax
    inv vec_push_str, "offset h_words", [r13-8]
    jmp 1b
2:  call helper_run
    jyes 3f
    call sb_begin
    inv sb_str, [error], [error+8]
    mov dil, 10
    call sb_char
    inv sb_flush, 2
    mov edi, 1
    call exit
3:  xor edi, edi
    call exit

# A window that is closed must not end us: what we write then goes nowhere.
leaf ignore_pipes
    sub rsp, 40
    mov qword ptr [rsp], 1          # SIG_IGN
    mov qword ptr [rsp+8], 0
    mov qword ptr [rsp+16], 0
    mov qword ptr [rsp+24], 0
    mov edi, 13
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    sys 13
    add rsp, 40
    ret

# → yes and rax, rdx: the next word of what it was asked
leaf next_arg
    mov rcx, [h_at]
    cmp rcx, [h_words+VEC_LEN]
    jae 1f
    inc qword ptr [h_at]
    shl rcx, 4
    add rcx, [h_words+VEC_AT]
    mov rax, [rcx]
    mov rdx, [rcx+8]
    mov ecx, 1
    test ecx, ecx
    ret
1:  xor eax, eax
    xor edx, edx
    ret

leaf new_strings
    mov edi, 16
    jmp vec_new

fn helper_run
    mov qword ptr [h_at], 0
    call new_strings
    mov [h_expect], rax
    call new_strings
    mov [h_install], rax
    call new_strings
    mov [h_launchers], rax
    call new_strings
    mov [h_debs], rax
    call new_strings
    mov [h_snaps], rax
    call next_arg
    jno 9f
    mov r12, rax
    mov r13, rdx
    if_is r12, r13, "delete", 1f
    if_is r12, r13, "update", 2f
    if_is r12, r13, "refresh", 3f
9:  fail_ "usage: app-manager-asm-helper delete remove|purge PACKAGE --expect LIST [--launcher PATH] | update WHAT... | refresh"
1:  call helper_delete
    done
2:  call helper_update
    done
3:  call next_arg
    jyes 9b
    call new_lists
    inv follow, rax, 0
    jyes 4f
    lit rdi, rsi, "apt could not get new package lists."
    call reason_or
    no
4:  yes

# rdi, rsi: what to say if the program itself said nothing about what went wrong
leaf reason_or
    ldstr rax, rdx, h_reason
    test rdx, rdx
    cmovz rax, rdi
    cmovz rdx, rsi
    ststr error, rax, rdx
    ret

# ---- deleting ----
fn helper_delete
    xor ebx, ebx                    # 1 remove, 2 purge
    call next_arg
    mov r12, rax
    mov r13, rdx
    if_is r12, r13, "launchers", 2f
    inc ebx
    if_is r12, r13, "remove", 1f
    inc ebx
    if_is r12, r13, "purge", 1f
    fail_ "it can delete only a package or launchers"
1:  call next_arg
    ststr h_package, rax, rdx
    inv valid_name, rax, rdx
    jyes 2f
    fail_ "that is not a package name"
2:  # its options
    call next_arg
    jno 6f
    mov r12, rax
    mov r13, rdx
    call next_arg
    jyes 21f
    fail_ "an option has no value"
21: mov r14, rax
    mov r15, rdx
    if_is r12, r13, "--expect", 3f
    if_is r12, r13, "--install", 4f
    if_is r12, r13, "--launcher", 5f
    fail_ "unknown option"
3:  inv add_commas, [h_expect], r14, r15
    jmp 2b
4:  inv add_commas, [h_install], r14, r15
    jmp 2b
5:  # only `.desktop` files straight in the two system folders for them
    inv path_parent, r14, r15
    mov r12, rax
    mov r13, rdx
    if_is r12, r13, "/usr/share/applications", 51f
    if_is r12, r13, "/usr/local/share/applications", 51f
    jmp 52f
51: inv path_ext, r14, r15
    mov r12, rax
    if_is r12, rdx, "desktop", 53f
52: fail_ "that is not a system launcher"
53: inv vec_push_str, [h_launchers], r14, r15
    jmp 2b
6:  test ebx, ebx
    jnz 61f
    mov rax, [h_launchers]
    cmp qword ptr [rax+VEC_LEN], 0
    jne 7f
    fail_ "nothing to do"
61: inv vec_has_str, [h_expect], [h_package], [h_package+8]
    jyes 62f
    fail_ "the expected packages do not include the one to remove"
62: # what apt would do now has to be what the user agreed to
    xor edx, edx
    cmp ebx, 2
    sete dl
    inv simulate, [h_package], [h_package+8]
    jno 99f
    inv vec_sort_strs, [h_expect]
    inv vec_dedup_strs, [h_expect]
    inv vec_sort_strs, [h_install]
    inv vec_dedup_strs, [h_install]
    inv same_strings, [sim_remove], [h_expect]
    jno 63f
    inv same_strings, [sim_install], [h_install]
    jyes 64f
63: fail_ "What would be removed has changed since you were asked. Open the dialog again to see the new list."
64: call deb_load
    jno 99f
    inv refusal, [h_package], [h_package+8], [sim_remove]
    test rax, rax
    jz 65f
    ststr error, rax, rdx
    no
65: call apt_begin
    cmp ebx, 2
    je 66f
    arg_lit "remove"
    jmp 67f
66: arg_lit "purge"
67: arg_lit "--"
    arg_str [h_package], [h_package+8]
    call argv_end
    inv follow, rax, 0
    jyes 7f
    lit rdi, rsi, "apt could not finish the removal."
    call reason_or
    no
7:  # launchers no package owns
    mov rax, [h_launchers]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
    test r12, r12
    jz 9f
    call deb_forget
    call deb_load
    jno 99f
    inv owners, [h_launchers]
    test rax, rax
    jnz 71f
    fail_ "dpkg's lists of files could not be read"
71: mov r14, rax
8:  test r12, r12
    jz 9f
    inv map_get, r14, [rbx], [rbx+8]
    jnz 81f
    inv unlink_path, [rbx], [rbx+8]
    test rax, rax
    jz 81f
    cmp rax, -2                     # it is gone already
    je 81f
    call sb_begin
    inv sb_str, [rbx], [rbx+8]
    say_ " could not be deleted"
    call sb_end
    ststr error, rax, rdx
    no
81: add rbx, 16
    dec r12
    jmp 8b
9:  yes
99: no

# rdi: list, rsi, rdx: `a,b,c`: adds each
fn add_commas, 4
    mov rbx, rdi
    lea rdi, [rbp+v3]
    call cursor_init
1:  lea rdi, [rbp+v3]
    mov dl, ','
    call next_part
    jno 2f
    inv vec_push_str, rbx, rax
    jmp 1b
2:  done
# rdi, rsi: two sorted lists of strings → yes if they are the same
fn same_strings
    mov r14, [rdi+VEC_LEN]
    cmp r14, [rsi+VEC_LEN]
    jne 9f
    mov rbx, [rdi+VEC_AT]
    mov r12, [rsi+VEC_AT]
1:  test r14, r14
    jz 8f
    inv str_eq, [rbx], [rbx+8], [r12], [r12+8]
    jno 9f
    add rbx, 16
    add r12, 16
    dec r14
    jmp 1b
8:  yes
9:  no

# ---- programs ----
# Begins a command for apt.
#
# apt closes the channel it reports on before it starts dpkg. Were that the standard output itself, the packages' scripts would have none,
# and theirs would go nowhere or into whatever file dpkg opens next.
fn apt_begin
    call argv_begin
    arg_lit "/bin/sh"
    arg_lit "-c"
    arg_lit "exec apt-get \"$@\" 3>&1"
    arg_lit "apt-get"
    arg_lit "-y"
    arg_lit "-o"
    arg_lit "APT::Status-Fd=3"
    arg_lit "-o"
    arg_lit "DPkg::Lock::Timeout=60"
    arg_lit "-o"
    arg_lit "Dpkg::Use-Pty=0"
    done
# → rax: the command that gets new package lists. By itself, apt calls it a success when it could not reach its sources and kept the old.
fn new_lists
    call apt_begin
    arg_lit "update"
    arg_lit "--error-on=any"
    call argv_end
    done

# Listens for `stop` from the window. When the window is gone there is nothing to read any more, and the update goes on.
fn hear, 4
    cmp qword ptr [h_ends], 0
    jne 9f
    mov dword ptr [rbp+v0], 0
    mov dword ptr [rbp+v0+4], 1
    lea rdi, [rbp+v0]
    inv poll, , 1, 0
    test rax, rax
    jle 9f
    lea rsi, [rbp+v3]
    inv sys_read, 0, , 24
    test rax, rax
    jle 8f
    cmp dword ptr [rbp+v3], 0x706f7473 # stop
    jne 9f
    mov qword ptr [h_stop], 1
    jmp 9f
8:  mov qword ptr [h_ends], 1
9:  mov rax, [h_stop]
    test rax, rax
    done

# rdi: words of a command, rsi: whether it may be ended when the window says so. Runs it to its end and hands on what it says, a line at a
# time, whether or not anybody is there to read it. → yes if it did its work; if not, `h_reason` has its own last word, if it had one
fn follow, 10
    .set f_may, v0
    .set f_fds, v2
    .set f_out, v3
    .set f_err, v4
    .set f_killed, v5
    mov [rbp+f_may], rsi
    mov qword ptr [rbp+f_killed], 0
    mov qword ptr [h_reason+8], 0
    inv proc_start, rdi, "P_GROUP|P_ROOT"
    mov rbx, rax
    mov edi, 1
    call vec_new
    mov [rbp+f_out], rax
    mov edi, 1
    call vec_new
    mov [rbp+f_err], rax
1:  cmp qword ptr [rbp+f_may], 0
    je 2f
    call hear
    jno 2f
    cmp qword ptr [rbp+f_killed], 0
    jne 2f
    mov qword ptr [rbp+f_killed], 1
    inv kill, [rbx+PROC_PID], 9
2:  mov rax, [rbx+PROC_OUTFD]
    mov [rbp+f_fds], eax
    mov dword ptr [rbp+f_fds+4], 1
    mov rax, [rbx+PROC_ERRFD]
    mov [rbp+f_fds+8], eax
    mov dword ptr [rbp+f_fds+12], 1
    and rax, [rbx+PROC_OUTFD]
    cmp rax, -1
    je 7f
    lea rdi, [rbp+f_fds]
    inv poll, , 2, 200
    test rax, rax
    jle 1b
    cmp word ptr [rbp+f_fds+6], 0
    je 4f
    inv drain, [rbx+PROC_OUTFD], [rbp+f_out]
    mov r12, rax
    inv pass_on, [rbp+f_out], 1, r12
    test r12, r12
    jnz 4f
    inv sys_close, [rbx+PROC_OUTFD]
    mov qword ptr [rbx+PROC_OUTFD], -1
4:  cmp word ptr [rbp+f_fds+14], 0
    je 1b
    inv drain, [rbx+PROC_ERRFD], [rbp+f_err]
    mov r12, rax
    inv pass_on, [rbp+f_err], 2, r12
    test r12, r12
    jnz 1b
    inv sys_close, [rbx+PROC_ERRFD]
    mov qword ptr [rbx+PROC_ERRFD], -1
    jmp 1b
7:  inv wait_for, [rbx+PROC_PID]
    test rax, rax
    jnz 8f
    yes
8:  no
# rdi: what has been read, rsi: where to, rdx: 0 at the end of it: passes whole lines on and keeps the rest
fn pass_on, 2
    mov r12, rdi
    mov r13, rsi
    mov [rbp+v0], rdx
    mov rbx, [r12+VEC_AT]
    mov r14, [r12+VEC_LEN]
1:  test r14, r14
    jz 9f
    inv find_byte, rbx, r14, 10
    mov r15, rax
    cmp rax, -1
    jne 2f
    cmp qword ptr [rbp+v0], 0
    jne 8f
    mov r15, r14
2:  # what apt calls an error
    if_starts rbx, r15, "E: ", 3f
    if_starts rbx, r15, "error: ", 4f
    jmp 5f
3:  lea rdi, [rbx+3]
    lea rsi, [r15-3]
    jmp 41f
4:  lea rdi, [rbx+7]
    lea rsi, [r15-7]
41: call trim
    test rdx, rdx
    jz 5f
    inv dup, rax, rdx
    ststr h_reason, rax, rdx
5:  call sb_begin
    inv sb_str, rbx, r15
    mov dil, 10
    call sb_char
    inv sb_flush, r13
    call sb_end
    lea rcx, [r15+1]
    cmp rcx, r14
    cmova rcx, r14
    add rbx, rcx
    sub r14, rcx
    jmp 1b
8:  # half a line: to the front
    mov rdi, [r12+VEC_AT]
    mov rsi, rbx
    mov rcx, r14
    rep movsb
9:  mov [r12+VEC_LEN], r14
    done

# ---- updating ----
.macro phase_ text
    lit rsi, rdx, "phase:\text\n"
    mov edi, 1
    call write_all
.endm

fn helper_update
1:  call next_arg
    jno 5f
    mov r12, rax
    mov r13, rdx
    if_is r12, r13, "packages", 2f
    if_is r12, r13, "snaps", 3f
    if_starts r12, r13, "deb:", 31f
    if_starts r12, r13, "snap:", 32f
    jmp 4f
2:  mov qword ptr [h_all], 1
    jmp 1b
3:  mov qword ptr [h_allsnaps], 1
    jmp 1b
31: add r12, 4
    sub r13, 4
    inv valid_name, r12, r13
    jno 4f
    inv vec_push_str, [h_debs], r12, r13
    jmp 1b
32: add r12, 5
    sub r13, 5
    inv snap_name, r12, r13
    jno 4f
    inv vec_push_str, [h_snaps], r12, r13
    jmp 1b
4:  fail_ "that is nothing that can be updated"
5:  mov rax, [h_debs]
    mov rcx, [h_snaps]
    mov rdx, [h_all]
    or rdx, [h_allsnaps]
    or rdx, [rax+VEC_LEN]
    or rdx, [rcx+VEC_LEN]
    jnz 6f
    fail_ "nothing to do"
6:  mov qword ptr [h_problems], 0
    call sb_begin
    mov rax, [h_debs]
    mov rax, [rax+VEC_LEN]
    or rax, [h_all]
    jz 7f
    call update_packages
    jyes 7f
    inc qword ptr [h_problems]
    inv sb_str, [error], [error+8]
7:  mov rax, [h_snaps]
    mov rax, [rax+VEC_LEN]
    or rax, [h_allsnaps]
    jz 8f
    call hear
    jyes 8f
    phase_ "snaps"
    call argv_begin
    arg_lit "snap"
    arg_lit "refresh"
    inv add_words, [h_snaps]
    call argv_end
    inv follow, rax, 0
    jyes 8f
    lit rdi, rsi, "Snap could not finish the update."
    call reason_or
    call 70f
    inv sb_str, [error], [error+8]
8:  call hear
    jno 9f
    call 70f
    say_ "Stopped."
9:  call sb_end
    ststr error, rax, rdx
    cmp qword ptr [h_problems], 0
    jne 10f
    yes
10: no
70: inc qword ptr [h_problems]
    cmp qword ptr [h_problems], 1
    je 71f
    mov dil, 32
    call sb_char
71: ret

# rdi: list: adds each to the command begun
fn add_words
    mov rbx, [rdi+VEC_AT]
    mov r12, [rdi+VEC_LEN]
1:  test r12, r12
    jz 9f
    arg_str [rbx], [rbx+8]
    add rbx, 16
    dec r12
    jmp 1b
9:  done

# rdi, rsi → yes for `firefox`, or `firefox_second` for a snap installed twice
leaf snap_name
    xor ecx, ecx
1:  cmp rcx, rsi
    jae 3f
    movzx eax, byte ptr [rdi+rcx]
    lea edx, [rax-'a']
    cmp edx, 26
    jb 2f
    lea edx, [rax-'0']
    cmp edx, 10
    jb 2f
    test rcx, rcx
    jz 4f
    cmp al, '-'
    je 2f
    cmp al, '_'
    jne 4f
2:  inc rcx
    jmp 1b
3:  test rsi, rsi
    setnz al
    movzx eax, al
    test eax, eax
    ret
4:  xor eax, eax
    ret

# rdi: 1 only to fetch → rax: the command that updates what was asked for
fn upgrade_command
    mov rbx, rdi
    call apt_begin
    # settings files the user has changed stay as they are
    arg_lit "-o"
    arg_lit "Dpkg::Options::=--force-confdef"
    arg_lit "-o"
    arg_lit "Dpkg::Options::=--force-confold"
    arg_lit "--no-remove"
    test rbx, rbx
    jz 1f
    arg_lit "--download-only"
1:  cmp qword ptr [h_all], 0
    je 2f
    arg_lit "--with-new-pkgs"
    arg_lit "upgrade"
    jmp 3f
2:  arg_lit "--only-upgrade"
    arg_lit "install"
    arg_lit "--"
    inv add_words, [h_debs]
3:  call argv_end
    done

# → rax: list of the packages apt has fetched and still has
fn downloads
    call new_strings
    mov r14, rax
    lit rdi, rsi, "/var/cache/apt/archives"
    call read_dir
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
1:  test r12, r12
    jz 9f
    if_ends [rbx], [rbx+8], ".deb", 2f
    jmp 3f
2:  inv vec_push_str, r14, [rbx], [rbx+8]
3:  add rbx, DIR_BYTES
    dec r12
    jmp 1b
9:  mov rax, r14
    done

fn update_packages, 6
    .set x_along, v0
    .set x_kept, v1
    .set x_ok, v2
    # Picks up an earlier installation that was cut short, such as by a power failure. Otherwise it does nothing.
    call argv_begin
    arg_lit "dpkg"
    arg_lit "--configure"
    arg_lit "-a"
    arg_lit "--force-confdef"
    arg_lit "--force-confold"
    call argv_end
    inv follow, rax, 0
    # Naming a package to apt says that the user wants it for its own sake. What came along with something else stays marked as such.
    # (asked about none, apt-mark lists them all)
    mov qword ptr [rbp+x_along], 0
    mov rax, [h_debs]
    cmp qword ptr [rax+VEC_LEN], 0
    je 1f
    call argv_begin
    arg_lit "apt-mark"
    arg_lit "showauto"
    arg_lit "--"
    inv add_words, [h_debs]
    call argv_end
    inv proc_run, rax, P_ROOT
    mov [rbp+x_along], rax
1:  call downloads
    mov [rbp+x_kept], rax
    cmp qword ptr [h_all], 0
    je 2f
    call 70f
2:  # Fetching comes apart from installing, because only the first can be broken off.
    phase_ "download"
    inv upgrade_command, 1
    inv follow, rax, 1
    jyes 3f
    call hear
    jyes 3f
    # With old package lists, apt asks for files that are gone.
    call 70f
    phase_ "download"
    inv upgrade_command, 1
    inv follow, rax, 1
    jyes 3f
    lit rdi, rsi, "apt could not finish the update."
    call reason_or
    call hear
    jyes 8f
    no
3:  call hear
    jyes 8f
    phase_ "install"
    inv upgrade_command, 0
    inv follow, rax, 0
    mov [rbp+x_ok], rax
    jnz 4f
    lit rdi, rsi, "apt could not finish the update."
    call reason_or
4:  # the marks
    mov rbx, [rbp+x_along]
    test rbx, rbx
    jz 5f
    inv trim, [rbx+PROC_OUT], [rbx+PROC_OUT+8]
    test rdx, rdx
    jz 5f
    lea rdi, [rbp+v5]
    inv cursor_init, , rax
    ldstr r12, r13, error
    call argv_begin
    arg_lit "apt-mark"
    arg_lit "auto"
    arg_lit "--"
41: lea rdi, [rbp+v5]
    call next_line
    jno 42f
    inv argv_add, rax, rdx
    jmp 41b
42: call argv_end
    inv follow, rax, 0
    ststr error, r12, r13
5:  cmp qword ptr [rbp+x_ok], 0
    je 9f
    # what was fetched for this is not needed any more
    call downloads
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
6:  test r12, r12
    jz 8f
    inv vec_has_str, [rbp+x_kept], [rbx], [rbx+8]
    jyes 7f
    lit rdi, rsi, "/var/cache/apt/archives/"
    inv concat, , , [rbx], [rbx+8]
    inv unlink_path, rax, rdx
7:  add rbx, 16
    dec r12
    jmp 6b
8:  yes
9:  no
70: phase_ "refresh"
    call new_lists
    inv follow, rax, 1
    ret
