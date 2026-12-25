# Carries a confirmed plan out: the application first, its data only once that worked.
.include "macros.inc"

.section .bss
.balign 8
.globl trashed, left_behind
trashed: .skip 8                    # bytes of data moved to the Trash
left_behind: .skip 8                # list of what could not be moved, and why

strs source_labels, "Debian", "Flatpak", "Snap", "AppImage", "By hand"

# rdi, rsi: path → yes once it is in the Trash, so a wrong choice can be undone from Files; no with an `error`
fn trash
    mov r12, rdi
    mov r13, rsi
    test r13, r13
    jz 8f
    cmp byte ptr [r12], '/'
    jne 8f
    call argv_begin
    arg_lit "gio"
    arg_lit "trash"
    arg_lit "--"
    arg_str r12, r13
    call argv_end
    inv proc_run, rax, 0
    mov rbx, rax
    cmp qword ptr [rbx+PROC_STATUS], 0
    jne 1f
    inv lexists, r12, r13
    jyes 7f
    yes
1:  # `gio: file:///a/b: Unable to trash file /a/b: Permission denied`: the caller says which file it was.
    inv trim, [rbx+PROC_ERR], [rbx+PROC_ERR+8]
    mov r12, rax
    mov r13, rdx
2:  lit rdx, rcx, ": "
    inv str_find, r12, r13
    cmp rax, -1
    je 3f
    lea r12, [r12+rax+2]
    sub r13, rax
    sub r13, 2
    jmp 2b
3:  test r13, r13
    jnz 4f
    fail_ "gio could not be started"
4:  ststr error, r12, r13
    no
7:  fail_ "it is still there"
8:  fail_ "that is not a full path"

# rdi, rsi: path: notes that it stays, with `error` as the reason
fn note_left
    mov r12, rdi
    mov r13, rsi
    call sb_begin
    inv sb_tilde, r12, r13
    say_ ": "
    inv sb_str, [error], [error+8]
    call sb_end
    mov rsi, rax
    inv vec_push_str, [left_behind]
    done

# rdi: list: adds `--launcher PATH` for each to the command begun
fn add_launchers
    mov rbx, [rdi+VEC_AT]
    mov r12, [rdi+VEC_LEN]
1:  test r12, r12
    jz 9f
    arg_lit "--launcher"
    arg_str [rbx], [rbx+8]
    add rbx, 16
    dec r12
    jmp 1b
9:  done
# rdi: list of names → rax, rdx: `a,b,c`
fn comma_list
    mov rbx, [rdi+VEC_AT]
    mov r12, [rdi+VEC_LEN]
    call sb_begin
1:  test r12, r12
    jz 9f
    inv sb_str, [rbx], [rbx+8]
    add rbx, 16
    dec r12
    jz 9f
    mov dil, ','
    call sb_char
    jmp 1b
9:  call sb_end
    done

# rdi: application, rsi: plan, rdx: list of the paths of its data the user ticked, 0 to keep all of it, package settings included
# → yes, with `trashed` and `left_behind`; no with `failure` and `error`
fn remove_app, 6
    .set z_index, v0
    .set z_program, v1
    .set z_verb, v2
    mov r14, rdi
    mov r15, rsi
    mov r13, rdx
    mov qword ptr [trashed], 0
    mov edi, 16
    call vec_new
    mov [left_behind], rax
    cmp qword ptr [r14+APP_LOCKED+8], 0
    je 1f
    inv set_failed, [r14+APP_LOCKED], [r14+APP_LOCKED+8]
    no
1:  call sb_begin
    say_ "Removing "
    inv sb_str, [r14+APP_NAME], [r14+APP_NAME+8]
    call sb_end
    # (half a removal is worse than all of it, so nothing here can be stopped)
    inv step, rax, rdx, 0
    mov qword ptr [rbp+z_program], 0
    mov rax, [r14+APP_SOURCE]
    cmp rax, FLATPAK
    je 20f
    cmp rax, SNAP
    je 30f
    cmp rax, DEBIAN
    jne 40f

    # ---- a package ----
    call helper_begin
    jno 99f
    arg_lit "delete"
    test r13, r13
    jnz 11f
    arg_lit "remove"
    jmp 12f
11: arg_lit "purge"
12: arg_str [r14+APP_IDENT], [r14+APP_IDENT+8]
    arg_lit "--expect"
    inv comma_list, [r15+PLAN_REMOVE]
    inv argv_add, rax, rdx
    mov rax, [r15+PLAN_INSTALL]
    cmp qword ptr [rax+VEC_LEN], 0
    je 13f
    arg_lit "--install"
    inv comma_list, [r15+PLAN_INSTALL]
    inv argv_add, rax, rdx
13: inv add_launchers, [r15+PLAN_SYSTEM]
    call argv_end
    inv run_command, rax, 1
    jno 99f
    call deb_forget
    call deb_load
    inv package_get, [r14+APP_IDENT], [r14+APP_IDENT+8]
    jnz 98f
    jmp 50f

20: # ---- a Flatpak ----
    call argv_begin
    arg_lit "flatpak"
    arg_lit "uninstall"
    cmp qword ptr [r14+APP_SYSTEM], 0
    je 21f
    arg_lit "--system"
    jmp 22f
21: arg_lit "--user"
22: arg_lit "--app"
    arg_lit "-y"
    arg_lit "--noninteractive"
    # Its folder goes to the Trash below, not away for good as `--delete-data` would have it.
    arg_str [r14+APP_IDENT], [r14+APP_IDENT+8]
    arg_str [r14+APP_BRANCH], [r14+APP_BRANCH+8]
    call argv_end
    inv run_command, rax, 0
    jno 99f
    inv flatpak_installed, r14
    jyes 98f
    jmp 50f

30: # ---- a snap ----
    # Snap deletes the data either way. Without `--purge` it saves a snapshot first, which `snap restore` brings back.
    call argv_begin
    arg_lit "snap"
    arg_lit "remove"
    test r13, r13
    jz 31f
    arg_lit "--purge"
31: arg_str [r14+APP_IDENT], [r14+APP_IDENT+8]
    call argv_end
    inv run_command, rax, 0
    jno 99f
    inv snap_version, [r14+APP_IDENT], [r14+APP_IDENT+8]
    jnz 98f
    jmp 50f

40: # ---- files ----
    mov qword ptr [rbp+z_program], 1
    mov rax, [r15+PLAN_SYSTEM]
    cmp qword ptr [rax+VEC_LEN], 0
    je 50f
    call helper_begin
    jno 99f
    arg_lit "delete"
    arg_lit "launchers"
    inv add_launchers, [r15+PLAN_SYSTEM]
    call argv_end
    inv run_command, rax, 1
    jno 99f

50: # its files, launchers, links and icons in the home folder
    mov qword ptr [rbp+z_index], 0
    mov rax, [r15+PLAN_FILES]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
51: test r12, r12
    jz 60f
    inv lexists, [rbx], [rbx+8]
    jno 55f
    inv path_parent, [rbx], [rbx+8]
    inv path_under, rax, rdx, [home], [home+8]
    jno 52f
    inv trash, [rbx], [rbx+8]
    jyes 54f
    jmp 53f
52: lit rax, rdx, "outside the home folder"
    ststr error, rax, rdx
53: # The program itself has to go; a launcher or an icon left behind is only worth a line.
    cmp qword ptr [rbp+z_program], 0
    je 56f
    cmp qword ptr [rbp+z_index], 0
    jne 56f
    call sb_begin
    inv sb_tilde, [rbx], [rbx+8]
    say_ " could not be moved to the Trash: "
    inv sb_str, [error], [error+8]
    call sb_end
    inv set_failed, rax, rdx
    no
56: inv note_left, [rbx], [rbx+8]
54: inc qword ptr [rbp+z_index]
55: add rbx, 16
    dec r12
    jmp 51b

60: # its data
    test r13, r13
    jz 90f
    lit rdi, rsi, "Moving its data to the Trash"
    inv step, , , 0
    mov rax, [r15+PLAN_DATA]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
61: test r12, r12
    jz 90f
    inv vec_has_str, r13, [rbx], [rbx+8]
    jno 64f
    inv lexists, [rbx], [rbx+8]
    jno 64f
    inv may_trash, [rbx], [rbx+8]
    jno 62f
    inv trash, [rbx], [rbx+8]
    jno 63f
    mov rax, [rbx+LEFT_SIZE]
    xor ecx, ecx
    test rax, rax
    cmovs rax, rcx
    add [trashed], rax
    jmp 64f
62: lit rax, rdx, "protected folder"
    ststr error, rax, rdx
63: inv note_left, [rbx], [rbx+8]
64: add rbx, LEFT_BYTES
    dec r12
    jmp 61b
90: yes
98: # it said it had worked, but nothing changed
    call sb_begin
    mov rax, [r14+APP_SOURCE]
    shl eax, 4
    inv sb_str, [source_labels+rax], [source_labels+rax+8]
    say_ " reported success, but "
    inv sb_str, [r14+APP_NAME], [r14+APP_NAME+8]
    say_ " is still installed."
    call sb_end
    inv set_failed, rax, rdx
99: no
