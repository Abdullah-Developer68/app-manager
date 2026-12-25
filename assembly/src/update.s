# Looks for newer versions and installs them: of one application, or of everything on the computer.
#
# Looking needs no password and changes nothing. What was found is kept in the cache folder until the package managers' own files change or
# a few hours have passed, because asking takes seconds.
.include "macros.inc"

.set FRESH, 3*3600                  # how long an answer counts, in seconds
.set PATIENCE, 60000                # without a connection, Flatpak tries for minutes

# rdi: three CHK_…, one for each of DEBIAN, FLATPAK, SNAP: makes them empty
fn checks_init
    mov rbx, rdi
    xor eax, eax
    mov ecx, CHK_BYTES*3
    rep stosb
    mov ecx, 3
1:  mov qword ptr [rbx+CHK_OFFERS+VEC_EACH], OFF_BYTES
    mov qword ptr [rbx+CHK_HELD+VEC_EACH], 16
    mov qword ptr [rbx+CHK_ORPHANS+VEC_EACH], 16
    add rbx, CHK_BYTES
    dec ecx
    jnz 1b
    done

# rdi: source → rax: changes when something of it does
fn stamp, 20
    mov rbx, rdi
    xor r12d, r12d
    cmp ebx, FLATPAK
    je 2f
    cmp ebx, SNAP
    je 3f
    lit rdx, rcx, "status"
    inv join, [dpkg_dir], [dpkg_dir+8]
    call 7f
    call sb_begin
    inv path_parent, [dpkg_dir], [dpkg_dir+8]
    inv sb_str, rax, rdx
    say_ "/apt/lists"
    call sb_end
    call 7f
    jmp 9f
2:  lit rax, rdx, "/var/lib/flatpak/.changed"
    call 7f
    lit rdx, rcx, "flatpak/.changed"
    inv join, [data], [data+8]
    call 7f
    jmp 9f
3:  lit rax, rdx, "/var/lib/snapd/snaps"
    call 7f
    lit rax, rdx, "/var/lib/snapd/sequence"
    call 7f
9:  mov rax, r12
    shr rax, 1                      # (so that it is written as a positive number)
    done
7:  lea rcx, [rbp+v19]
    mov rdi, rax
    mov rsi, rdx
    inv stat_path, , , rcx
    jno 8f
    imul rax, [rbp+v19+88], 1000000000
    add rax, [rbp+v19+96]
    rol r12, 7
    xor r12, rax
8:  ret

# ---- the file they are kept in ----
# Its lines: `s` source, time, stamp, problem · `o` source, key, name, old, new, bytes · `h` source, key · `n` source, key
fn updates_file
    lit rdx, rcx, "updates"
    inv join, [own_cache], [own_cache+8]
    done

# rdi: three CHK_…: what was found last time, without what has been overtaken since
fn updates_load, 14
    mov r15, rdi
    call checks_init
    call updates_file
    inv read_file, rax, rdx
    test rax, rax
    jz 9f
    lea rdi, [rbp+v3]
    inv cursor_init, , rax
1:  lea rdi, [rbp+v3]
    call next_line
    jno 9f
    test rdx, rdx
    jz 1b
    lea rdi, [rbp+v7]
    inv cursor_init, , rax
    call 70f
    movzx r14d, byte ptr [rax]
    call 70f
    inv parse_num, rax, rdx
    cmp rax, 2
    ja 1b
    mov r13, rax
    imul rbx, rax, CHK_BYTES
    add rbx, r15
    cmp r14b, 's'
    jne 2f
    inv stamp, r13
    mov r12, rax
    call 70f
    inv parse_num, rax, rdx
    mov [rbx+CHK_AT], rax
    call 70f
    inv parse_num, rax, rdx
    mov [rbx+CHK_STAMP], rax
    cmp rax, r12
    jne 1b
    call 70f
    ststr rbx+CHK_PROBLEM, rax, rdx
    mov qword ptr [rbx+CHK_KNOWN], 1
    jmp 1b
2:  cmp qword ptr [rbx+CHK_KNOWN], 0
    je 1b
    cmp r14b, 'o'
    jne 4f
    lea rdi, [rbx+CHK_OFFERS]
    call vec_push
    mov r12, rax
    mov [r12+OFF_SOURCE], r13
    call 70f
    ststr r12+OFF_KEY, rax, rdx
    call 70f
    ststr r12+OFF_NAME, rax, rdx
    call 70f
    ststr r12+OFF_OLD, rax, rdx
    call 70f
    ststr r12+OFF_NEW, rax, rdx
    call 70f
    inv parse_num, rax, rdx
    mov rcx, -1
    cmovz rax, rcx
    mov [r12+OFF_DOWNLOAD], rax
    jmp 1b
4:  lea r12, [rbx+CHK_HELD]
    cmp r14b, 'h'
    je 5f
    lea r12, [rbx+CHK_ORPHANS]
5:  call 70f
    inv vec_push_str, r12, rax
    jmp 1b
9:  done
70: lea rdi, [rbp+v7]
    mov dl, 9
    call next_part
    jnz 71f
    xor edx, edx
71: ret

# rdi: three CHK_…
fn updates_save, 4
    mov rbx, rdi
    call sb_begin
    xor r12d, r12d
1:  cmp qword ptr [rbx+CHK_KNOWN], 0
    je 8f
    mov edi, 's'
    call 70f
    inv sb_num, [rbx+CHK_AT]
    call 71f
    inv sb_num, [rbx+CHK_STAMP]
    call 71f
    inv sb_str, [rbx+CHK_PROBLEM], [rbx+CHK_PROBLEM+8]
    call 72f
    mov r13, [rbx+CHK_OFFERS+VEC_AT]
    mov r14, [rbx+CHK_OFFERS+VEC_LEN]
2:  test r14, r14
    jz 3f
    mov edi, 'o'
    call 70f
    inv sb_str, [r13+OFF_KEY], [r13+OFF_KEY+8]
    call 71f
    inv sb_str, [r13+OFF_NAME], [r13+OFF_NAME+8]
    call 71f
    inv sb_str, [r13+OFF_OLD], [r13+OFF_OLD+8]
    call 71f
    inv sb_str, [r13+OFF_NEW], [r13+OFF_NEW+8]
    call 71f
    inv sb_num, [r13+OFF_DOWNLOAD]
    call 72f
    add r13, OFF_BYTES
    dec r14
    jmp 2b
3:  mov r15d, 'h'
    mov r13, [rbx+CHK_HELD+VEC_AT]
    mov r14, [rbx+CHK_HELD+VEC_LEN]
    call 4f
    mov r15d, 'n'
    mov r13, [rbx+CHK_ORPHANS+VEC_AT]
    mov r14, [rbx+CHK_ORPHANS+VEC_LEN]
    call 4f
8:  add rbx, CHK_BYTES
    inc r12
    cmp r12, 3
    jb 1b
    call sb_end
    mov r13, rax
    mov r14, rdx
    call updates_file
    inv write_file, rax, rdx, r13, r14, 0644
    done
4:  test r14, r14
    jz 5f
    mov edi, r15d
    call 70f
    inv sb_str, [r13], [r13+8]
    call 72f
    add r13, 16
    dec r14
    jmp 4b
5:  ret
70: call sb_char
    call 71f
    inv sb_num, r12
71: mov dil, 9
    jmp sb_char
72: mov dil, 10
    jmp sb_char

# rdi: a CHK_… → yes if it has to be asked again
fn overdue
    cmp qword ptr [rdi+CHK_KNOWN], 0
    je 8f
    cmp qword ptr [rdi+CHK_PROBLEM+8], 0
    jne 8f
    mov rbx, [rdi+CHK_AT]
    call now
    sub rax, rbx
    cmp rax, FRESH
    jae 8f
    no
8:  yes

# Gets new package lists for apt → yes, or no with an `error`
fn refresh_lists
    call helper_begin
    jno 9f
    arg_lit "refresh"
    call argv_end
    inv run_command, rax, 1
9:  done

# rdi: source, rsi: an empty CHK_…: asks the source what is new. Takes seconds.
fn check_source
    mov r12, rdi
    mov rbx, rsi
    # (before asking: what changes meanwhile makes the answer old)
    call stamp
    mov [rbx+CHK_STAMP], rax
    mov qword ptr [error+8], 0
    cmp r12, FLATPAK
    je 1f
    cmp r12, SNAP
    je 2f
    inv check_debian, rbx
    jmp 3f
1:  inv check_flatpak, rbx
    jmp 3f
2:  inv check_snap, rbx
3:  call now
    mov [rbx+CHK_AT], rax
    mov qword ptr [rbx+CHK_KNOWN], 1
    ldstr rax, rdx, error
    ststr rbx+CHK_PROBLEM, rax, rdx
    done

.section .rodata.text
no_internet: .ascii "There is no answer from the internet."
.set NO_INTERNET, . - no_internet

# rdi: program that was started → yes and rax, rdx: what it said; no with an `error`. One that is not installed has nothing to say.
fn answer_of
    mov rbx, rdi
    inv proc_finish, rbx, PATIENCE
    mov r12, rax
    mov rcx, [rbx+PROC_STATUS]
    test rcx, rcx
    jz 1f
    cmp rcx, 127
    je 2f
    test r12, r12
    jnz 3f
    inv lower, [rbx+PROC_ERR], [rbx+PROC_ERR+8]
    inv offline, rax, rdx
    jyes 3f
    inv last_word, [rbx+PROC_ERR], [rbx+PROC_ERR+8]
    ststr error, rax, rdx
    no
3:  mov eax, offset no_internet
    mov edx, NO_INTERNET
    ststr error, rax, rdx
    no
2:  mov qword ptr [rbx+PROC_OUT+8], 0
1:  ldstr rax, rdx, rbx+PROC_OUT
    mov ecx, 1
    test ecx, ecx
    done

# rdi, rsi: package as apt writes it (`foo:i386`) → rax, rdx: the key an application made of it has
fn debian_key
    mov r12, rdi
    mov r13, rsi
    inv find_byte, r12, r13, ':'
    cmp rax, -1
    cmovne r13, rax
    lit rdi, rsi, "deb:"
    inv concat, , , r12, r13
    done

fn check_debian
    mov rbx, rdi
    call argv_begin
    arg_lit "apt"
    arg_lit "list"
    arg_lit "--installed"
    call argv_end
    inv proc_start, rax, P_CUTF8
    mov r12, rax
    # one question for the versions, for what is held back, and for the sizes
    call argv_begin
    arg_lit "apt-get"
    arg_lit "-y"
    arg_lit "-V"
    arg_lit "--print-uris"
    arg_lit "-o"
    arg_lit "Debug::NoLocking=1"
    arg_lit "--with-new-pkgs"
    arg_lit "upgrade"
    call argv_end
    inv proc_start, rax, P_CUTF8
    mov r13, rax
    # (both at once, or one that waits for us to listen would hold up the other)
    inv answer_of, r12
    jno 1f
    inv parse_orphans, rbx, rax, rdx
1:  mov qword ptr [error+8], 0
    inv answer_of, r13
    jno 2f
    inv parse_upgrade, rbx, rax, rdx
    done
2:  mov qword ptr [rbx+CHK_ORPHANS+VEC_LEN], 0
    done

# rdi: CHK_…, rsi, rdx: what `apt list` said.
# `brave-browser/now 1.100.58 amd64 [installed,local]`: installed, but in none of the package lists.
fn parse_orphans, 8
    mov rbx, rdi
    lea rdi, [rbp+v3]
    call cursor_init
1:  lea rdi, [rbp+v3]
    call next_line
    jno 9f
    mov r12, rax
    mov r13, rdx
    lit rdx, rcx, "/now "
    inv str_find, r12, r13
    cmp rax, -1
    je 1b
    mov r14, rax
    inv find_last, r12, r13, '['
    test rax, rax
    js 1b
    lea rsi, [r12+rax+1]
    mov rdx, r13
    sub rdx, rax
    dec rdx
    jle 1b
    cmp byte ptr [rsi+rdx-1], ']'
    jne 2f
    dec rdx
2:  lea rdi, [rbp+v7]
    call cursor_init
3:  lea rdi, [rbp+v7]
    mov dl, ','
    call next_part
    jno 1b
    mov r15, rax
    if_is r15, rdx, "local", 4f
    jmp 3b
4:  inv debian_key, r12, r14
    mov rsi, rax
    lea rdi, [rbx+CHK_ORPHANS]
    call vec_push_str
    jmp 1b
9:  done

# rdi: CHK_…, rsi, rdx: what `apt-get -V --print-uris upgrade` said:
#
#     The following packages will be upgraded:
#        vlc (3.0.20-3 => 3.0.21-1)
#     'http://…/vlc_3.0.21-1_amd64.deb' vlc_3.0.21-1_amd64.deb 36634 MD5Sum:…
fn parse_upgrade, 12
    .set u_list, v0                 # 0 something else, 1 comes, 2 held
    .set u_files, v1                # name, architecture and size of each file: 40 bytes
    .set u_sum, v2
    mov rbx, rdi
    lea rdi, [rbp+v5]
    call cursor_init
    mov edi, 40
    call vec_new
    mov [rbp+u_files], rax
    mov qword ptr [rbp+u_list], 0
1:  lea rdi, [rbp+v5]
    call next_line
    jno 20f
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz 10f
    if_starts r12, r13, "The following", 2f
    cmp byte ptr [r12], 39
    je 5f
    cmp byte ptr [r12], 32
    jne 10f
    cmp byte ptr [r12+1], 32
    je 7f
    jmp 1b
2:  mov qword ptr [rbp+u_list], 1
    if_has r12, r13, "will be upgraded", 1b
    if_has r12, r13, "NEW packages", 1b
    mov qword ptr [rbp+u_list], 2
    if_has r12, r13, "kept back", 1b
    if_has r12, r13, "deferred due to phasing", 1b
10: mov qword ptr [rbp+u_list], 0
    jmp 1b
5:  # a file
    lea rdi, [rbp+v8]
    inv cursor_init, , r12, r13
    lea rdi, [rbp+v8]
    call next_word
    lea rdi, [rbp+v8]
    call next_word
    jno 1b
    mov r12, rax
    mov r13, rdx
    lea rdi, [rbp+v8]
    call next_word
    jno 1b
    inv parse_num, rax, rdx
    jno 1b
    mov r14, rax
    if_ends r12, r13, ".deb", 51f
    jmp 52f
51: sub r13, 4
52: inv find_byte, r12, r13, '_'
    cmp rax, -1
    je 1b
    mov r15, rax
    inv vec_push, [rbp+u_files]
    mov [rax], r12
    mov [rax+8], r15
    mov [rax+32], r14
    mov r15, rax
    inv find_last, r12, r13, '_'
    lea rcx, [r12+rax+1]
    mov [r15+16], rcx
    sub r13, rax
    dec r13
    mov [r15+24], r13
    jmp 1b
7:  # a package
    cmp qword ptr [rbp+u_list], 0
    je 1b
    inv trim, r12, r13
    mov r12, rax
    mov r13, rdx
    lit rdx, rcx, " ("
    inv str_find, r12, r13
    cmp rax, -1
    je 1b
    mov r14, rax                    # length of the name
    cmp qword ptr [rbp+u_list], 2
    jne 71f
    inv debian_key, r12, r14
    mov rsi, rax
    lea rdi, [rbx+CHK_HELD]
    call vec_push_str
    jmp 1b
71: lea rdi, [rbx+CHK_OFFERS]
    call vec_push
    mov r15, rax
    mov [r15+OFF_NAME], r12
    mov [r15+OFF_NAME+8], r14
    mov qword ptr [r15+OFF_SOURCE], DEBIAN
    lea r12, [r12+r14+2]
    sub r13, r14
    sub r13, 2
    jz 1b
    cmp byte ptr [r12+r13-1], ')'
    jne 72f
    dec r13
72: lit rdx, rcx, " => "
    inv str_find, r12, r13
    mov [r15+OFF_NEW], r12
    mov [r15+OFF_NEW+8], r13
    cmp rax, -1
    je 1b
    mov [r15+OFF_OLD], r12
    mov [r15+OFF_OLD+8], rax
    add [r15+OFF_NEW], rax
    add qword ptr [r15+OFF_NEW], 4
    sub [r15+OFF_NEW+8], rax
    sub qword ptr [r15+OFF_NEW+8], 4
    jmp 1b

20: # now the keys and the sizes. One for another architecture is written `name:i386`.
    mov r12, [rbx+CHK_OFFERS+VEC_AT]
    mov r13, [rbx+CHK_OFFERS+VEC_LEN]
21: test r13, r13
    jz 90f
    inv find_byte, [r12+OFF_NAME], [r12+OFF_NAME+8], ':'
    mov r14, rax                    # -1: the computer's own
    mov r15, rax
    cmp rax, -1
    cmove r15, [r12+OFF_NAME+8]     # length without the architecture
    # it has the application's key, unless the computer's own one is updated too
    cmp r14, -1
    je 22f
    inv has_offer, rbx, [r12+OFF_NAME], r15
    jno 22f
    lit rdi, rsi, "deb:"
    inv concat, , , [r12+OFF_NAME], [r12+OFF_NAME+8]
    jmp 23f
22: inv debian_key, [r12+OFF_NAME], [r12+OFF_NAME+8]
23: ststr r12+OFF_KEY, rax, rdx
    # (nothing to fetch: it is on the disk already)
    mov qword ptr [rbp+u_sum], 0
    mov rax, [rbp+u_files]
    mov rcx, [rax+VEC_AT]
    mov [rbp+v3], rcx
    mov rcx, [rax+VEC_LEN]
    mov [rbp+v4], rcx
24: cmp qword ptr [rbp+v4], 0
    je 28f
    mov rax, [rbp+v3]
    inv str_eq, [rax], [rax+8], [r12+OFF_NAME], r15
    jno 27f
    mov rax, [rbp+v3]
    cmp r14, -1
    je 25f
    # this architecture
    mov rdx, [r12+OFF_NAME]
    lea rdx, [rdx+r14+1]
    mov rcx, [r12+OFF_NAME+8]
    sub rcx, r14
    dec rcx
    inv str_eq, [rax+16], [rax+24]
    jno 27f
    jmp 26f
25: # any that is not the file of another offer
    call sb_begin
    inv sb_str, [r12+OFF_NAME], r15
    mov dil, ':'
    call sb_char
    mov rax, [rbp+v3]
    inv sb_str, [rax+16], [rax+24]
    call sb_end
    mov rsi, rax
    inv has_offer, rbx
    jyes 27f
26: mov rax, [rbp+v3]
    mov rax, [rax+32]
    add [rbp+u_sum], rax
27: add qword ptr [rbp+v3], 40
    dec qword ptr [rbp+v4]
    jmp 24b
28: mov rax, [rbp+u_sum]
    mov [r12+OFF_DOWNLOAD], rax
    add r12, OFF_BYTES
    dec r13
    jmp 21b
90: done
# rdi: CHK_…, rsi, rdx: name → yes if there is an offer of exactly this name
fn has_offer
    mov r12, rsi
    mov r13, rdx
    mov rbx, [rdi+CHK_OFFERS+VEC_AT]
    mov r14, [rdi+CHK_OFFERS+VEC_LEN]
1:  test r14, r14
    jz 9f
    inv str_eq, [rbx+OFF_NAME], [rbx+OFF_NAME+8], r12, r13
    jyes 8f
    add rbx, OFF_BYTES
    dec r14
    jmp 1b
8:  yes
9:  no

fn check_flatpak, 2
    mov rbx, rdi
    lit rdi, rsi, "--system"
    call 70f
    mov r12, rax
    lit rdi, rsi, "--user"
    call 70f
    mov r13, rax
    mov qword ptr [rbp+v0], 0
    inv answer_of, r12
    jno 1f
    lit rcx, r8, "system"
    inv parse_flatpaks, rbx, rax, rdx
1:  inv answer_of, r13
    jno 2f
    lit rcx, r8, "user"
    inv parse_flatpaks, rbx, rax, rdx
2:  done
70: mov r14, rdi
    mov r15, rsi
    call argv_begin
    arg_lit "flatpak"
    arg_lit "remote-ls"
    arg_lit "--updates"
    arg_str r14, r15
    arg_lit "--columns=ref,name,version,download-size"
    call argv_end
    inv proc_start, rax, P_CUTF8
    ret

# rdi: CHK_…, rsi, rdx: what it said, rcx, r8: `system` or `user`
fn parse_flatpaks, 14
    mov rbx, rdi
    mov [rbp+v0], rcx
    mov [rbp+v1], r8
    lea rdi, [rbp+v4]
    call cursor_init
1:  lea rdi, [rbp+v4]
    call next_line
    jno 9f
    lea rdi, [rbp+v7]
    inv cursor_init, , rax
    call 70f
    mov r12, rax                    # `app/org.example.App/x86_64/stable`
    mov r13, rdx
    # its four parts
    lea rdi, [rbp+v10]
    inv cursor_init, , r12, r13
    lea rdi, [rbp+v10]
    mov dl, '/'
    call next_part
    mov r14, rdx                    # length of `app` or `runtime`
    lea rdi, [rbp+v10]
    mov dl, '/'
    call next_part
    jno 1b
    mov [rbp+v11], rax              # id
    mov [rbp+v12], rdx
    lea rdi, [rbp+v10]
    mov dl, '/'
    call next_part
    jno 1b
    lea rdi, [rbp+v10]
    mov dl, '/'
    call next_part
    jno 1b
    mov [rbp+v13], rax              # branch
    mov r15, rdx
    lea rdi, [rbx+CHK_OFFERS]
    call vec_push
    push rax
    push rax
    call sb_begin
    say_ "flatpak:"
    inv sb_str, [rbp+v0], [rbp+v1]
    mov dil, ':'
    call sb_char
    if_is r12, r14, "app", 2f
    inv sb_str, r12, r13
    jmp 3f
2:  inv sb_str, [rbp+v11], [rbp+v12]
    mov dil, ':'
    call sb_char
    inv sb_str, [rbp+v13], r15
3:  call sb_end
    pop r12
    pop r12
    ststr r12+OFF_KEY, rax, rdx
    mov qword ptr [r12+OFF_SOURCE], FLATPAK
    call 70f
    test rdx, rdx
    jnz 4f
    mov rax, [rbp+v11]
    mov rdx, [rbp+v12]
    jmp 5f
4:  cmp r14, 3
    je 5f
    # several runtimes of one name can be there at once
    mov r13, rax
    mov r14, rdx
    call sb_begin
    inv sb_str, r13, r14
    say_ " ("
    inv sb_str, [rbp+v13], r15
    say_ ")"
    call sb_end
5:  ststr r12+OFF_NAME, rax, rdx
    call 70f
    ststr r12+OFF_NEW, rax, rdx
    call 70f
    inv parse_size, rax, rdx
    mov [r12+OFF_DOWNLOAD], rax
    jmp 1b
9:  done
70: lea rdi, [rbp+v7]
    mov dl, 9
    call next_part
    jnz 71f
    xor edx, edx
71: mov rdi, rax
    mov rsi, rdx
    jmp trim

.set J_NEXT, 48
fn check_snap, 2
    mov rbx, rdi
    lit rdi, rsi, "/run/snapd.socket"
    call exists
    jno 9f
    lit rdi, rsi, "/v2/find?select=refresh"
    call snap_answer
    jz 8f
    inv snap_results, rax, rdx
    mov r12, rax
    test rax, rax
    jz 9f
1:  lea rdi, [rbx+CHK_OFFERS]
    call vec_push
    mov r13, rax
    mov qword ptr [r13+OFF_SOURCE], SNAP
    lit rsi, rdx, "name"
    inv json_get_text, r12
    ststr r13+OFF_NAME, rax, rdx
    mov rcx, rdx
    mov rdx, rax
    lit rdi, rsi, "snap:"
    call concat
    ststr r13+OFF_KEY, rax, rdx
    lit rsi, rdx, "version"
    inv json_get_text, r12
    ststr r13+OFF_NEW, rax, rdx
    lit rsi, rdx, "download-size"
    inv json_get_text, r12
    inv parse_num, rax, rdx
    test rax, rax
    mov rcx, -1
    cmovz rax, rcx
    mov [r13+OFF_DOWNLOAD], rax
    inv snap_version, [r13+OFF_NAME], [r13+OFF_NAME+8]
    ststr r13+OFF_OLD, rax, rdx
    mov r12, [r12+J_NEXT]
    test r12, r12
    jnz 1b
9:  mov qword ptr [error+8], 0
    done
8:  inv lower, [error], [error+8]
    inv offline, rax, rdx
    jno 7f
    mov eax, offset no_internet
    mov edx, NO_INTERNET
    ststr error, rax, rdx
7:  done

# rdi: list of applications, rsi: three CHK_…: notes in each application what was found for it
fn mark_updates, 2
    mov r14, rdi
    mov r15, rsi
    mov edi, 100
    call map_new
    mov [rbp+v0], rax
    mov r13d, 3
1:  mov rbx, [r15+CHK_OFFERS+VEC_AT]
    mov r12, [r15+CHK_OFFERS+VEC_LEN]
2:  test r12, r12
    jz 3f
    inv map_put, [rbp+v0], [rbx+OFF_KEY], [rbx+OFF_KEY+8]
    mov [rax], rbx
    add rbx, OFF_BYTES
    dec r12
    jmp 2b
3:  add r15, CHK_BYTES
    dec r13d
    jnz 1b
    mov rbx, [r14+VEC_AT]
    mov r12, [r14+VEC_LEN]
4:  test r12, r12
    jz 9f
    mov r13, [rbx]
    mov qword ptr [r13+APP_UPDATE], 0
    inv map_get, [rbp+v0], [r13+APP_KEY], [r13+APP_KEY+8]
    jz 7f
    mov r14, [rax]
    # (one for another version than the installed one was found before something else updated it)
    cmp qword ptr [r14+OFF_OLD+8], 0
    je 6f
    cmp qword ptr [r13+APP_VERSION+8], 0
    je 6f
    inv str_eq, [r14+OFF_OLD], [r14+OFF_OLD+8], [r13+APP_VERSION], [r13+APP_VERSION+8]
    jno 7f
6:  mov [r13+APP_UPDATE], r14
    cmp qword ptr [r14+OFF_OLD+8], 0
    jne 7f
    inv dup, [r13+APP_VERSION], [r13+APP_VERSION+8]
    ststr r14+OFF_OLD, rax, rdx
7:  add rbx, 8
    dec r12
    jmp 4b
9:  done

# rdi: list of applications, rsi: three CHK_… → rax: list of offers that belong to no application: libraries, runtimes, the system itself
fn update_parts, 2
    mov r15, rsi
    mov rbx, [rdi+VEC_AT]
    mov r12, [rdi+VEC_LEN]
    mov edi, 300
    call map_new
    mov r14, rax
1:  test r12, r12
    jz 2f
    mov rax, [rbx]
    inv map_put, r14, [rax+APP_KEY], [rax+APP_KEY+8]
    add rbx, 8
    dec r12
    jmp 1b
2:  mov edi, 8
    call vec_new
    mov [rbp+v0], rax
    mov r13d, 3
3:  mov rbx, [r15+CHK_OFFERS+VEC_AT]
    mov r12, [r15+CHK_OFFERS+VEC_LEN]
4:  test r12, r12
    jz 6f
    inv map_get, r14, [rbx+OFF_KEY], [rbx+OFF_KEY+8]
    jnz 5f
    inv vec_push_q, [rbp+v0], rbx
5:  add rbx, OFF_BYTES
    dec r12
    jmp 4b
6:  add r15, CHK_BYTES
    dec r13d
    jnz 3b
    mov rax, [rbp+v0]
    inv sort, [rax+VEC_AT], [rax+VEC_LEN], 8, "offset cmp_offers"
    mov rax, [rbp+v0]
    done
fn cmp_offers, 2
    mov rbx, [rdi]
    mov r12, [rsi]
    mov rax, [rbx+OFF_SOURCE]
    sub rax, [r12+OFF_SOURCE]
    jnz 9f
    inv lower, [rbx+OFF_NAME], [rbx+OFF_NAME+8]
    mov r13, rax
    mov r14, rdx
    inv lower, [r12+OFF_NAME], [r12+OFF_NAME+8]
    mov rcx, rdx
    mov rdx, rax
    inv str_cmp, r13, r14
9:  done

# ---- installing ----
# rdi: application → yes once it is updated, with whatever else its new version needs. Nothing is ever removed for it.
fn update_app, 2
    mov r14, rdi
    call sb_begin
    say_ "Updating "
    inv sb_str, [r14+APP_NAME], [r14+APP_NAME+8]
    call sb_end
    inv step, rax, rdx, 0
    mov rax, [r14+APP_SOURCE]
    cmp rax, FLATPAK
    je 2f
    cmp rax, SNAP
    je 3f
    cmp rax, DEBIAN
    je 1f
    failed_ "No package manager knows it, so it has to update itself."
1:  call helper_begin
    jno 9f
    arg_lit "update"
    lit rdi, rsi, "deb:"
    inv concat, , , [r14+APP_IDENT], [r14+APP_IDENT+8]
    inv argv_add, rax, rdx
    call argv_end
    inv run_command, rax, 1
    jno 9f
    call deb_forget
    call deb_load
    inv package_get, [r14+APP_IDENT], [r14+APP_IDENT+8]
    jz 8f
    inv str_eq, [rax+PKG_VERSION], [rax+PKG_VERSION+8], [r14+APP_VERSION], [r14+APP_VERSION+8]
    jno 8f
    failed_ "apt has no newer version that can be installed now."
2:  inv flatpak_commit, r14
    mov r12, rax
    mov r13, rdx
    call argv_begin
    arg_lit "flatpak"
    arg_lit "update"
    cmp qword ptr [r14+APP_SYSTEM], 0
    je 21f
    arg_lit "--system"
    jmp 22f
21: arg_lit "--user"
22: arg_lit "--app"
    arg_lit "-y"
    arg_lit "--noninteractive"
    call sb_begin
    inv sb_str, [r14+APP_IDENT], [r14+APP_IDENT+8]
    say_ "//"
    inv sb_str, [r14+APP_BRANCH], [r14+APP_BRANCH+8]
    call sb_end
    inv argv_add, rax, rdx
    call argv_end
    inv run_command, rax, 0
    jno 9f
    # It calls it a success when it could not fetch anything.
    test r12, r12
    jz 8f
    inv flatpak_commit, r14
    test rax, rax
    jz 8f
    mov rcx, rdx
    mov rdi, rax
    inv str_eq, , rcx, r12, r13
    jno 8f
    failed_ "Flatpak could not get a newer version. Check the internet connection and try again."
3:  call helper_begin
    jno 9f
    arg_lit "update"
    lit rdi, rsi, "snap:"
    inv concat, , , [r14+APP_IDENT], [r14+APP_IDENT+8]
    inv argv_add, rax, rdx
    call argv_end
    inv run_command, rax, 1
    jno 9f
8:  yes
9:  no

# rdi: three CHK_…: updates everything there is something new for. A source that fails does not keep the others from being updated.
fn update_all, 2
    mov r14, rdi
    lit rdi, rsi, "Updating everything"
    inv step, , , 0
    call sb_begin                   # what went wrong
    # What needs the password comes first, while whoever knows it is still there.
    mov rax, [r14+CHK_OFFERS+VEC_LEN]
    or rax, [r14+CHK_BYTES*SNAP+CHK_OFFERS+VEC_LEN]
    jz 3f
    call helper_begin
    jno 2f
    arg_lit "update"
    cmp qword ptr [r14+CHK_OFFERS+VEC_LEN], 0
    je 1f
    arg_lit "packages"
1:  cmp qword ptr [r14+CHK_BYTES*SNAP+CHK_OFFERS+VEC_LEN], 0
    je 11f
    arg_lit "snaps"
11: call argv_end
    inv run_command, rax, 1
    jyes 3f
2:  cmp qword ptr [failure], FAILED
    jne 9f
    inv sb_str, [error], [error+8]
3:  mov r12, [r14+CHK_BYTES*FLATPAK+CHK_OFFERS+VEC_LEN]
    test r12, r12
    jz 7f
    call stop_asked
    jno 4f
    mov qword ptr [failure], STOPPED
    jmp 9f
4:  # Flatpak names each one as it begins with it.
    mov [count_of], r12
    mov qword ptr [count_done], 0
    call argv_begin
    arg_lit "flatpak"
    arg_lit "update"
    arg_lit "-y"
    arg_lit "--noninteractive"
    call argv_end
    inv run_command, rax, 0
    mov r13, rax
    mov rbx, [count_done]
    mov qword ptr [count_of], 0
    test r13, r13
    jnz 5f
    cmp qword ptr [failure], FAILED
    jne 9f
    call 70f
    inv sb_str, [error], [error+8]
    jmp 7f
5:  test rbx, rbx
    jnz 7f
    call 70f
    say_ "Flatpak could not get its updates."
7:  call sb_len
    test rax, rax
    jnz 8f
    call sb_end
    yes
8:  call sb_end
    inv set_failed, rax, rdx
    no
9:  call sb_end
    no
70: call sb_len
    test rax, rax
    jz 71f
    mov dil, 32
    jmp sb_char
71: ret
