# What removing an application would do, worked out before anything is touched so it can be shown and confirmed.
.include "macros.inc"

# rdi: application, rsi: list of all → rax: the plan, or 0 and an `error`
fn plan_make, 4
    .set p_apt, v0
    mov r14, rdi
    mov r15, rsi
    cmp qword ptr [r14+APP_LOCKED+8], 0
    je 1f
    ldstr rax, rdx, r14+APP_LOCKED
    ststr error, rax, rdx
    no
1:  mov edi, PLAN_BYTES
    call alloc
    mov rbx, rax
    # (apt's answer takes longest: the rest is worked out meanwhile)
    mov qword ptr [rbp+p_apt], 0
    cmp qword ptr [r14+APP_SOURCE], DEBIAN
    jne 2f
    inv foresee_begin, [r14+APP_IDENT], [r14+APP_IDENT+8]
    mov [rbp+p_apt], rax
2:  inv app_files, r14
    inv with_launchers, r14, r15, rax, rbx
    inv leftovers_find, r14, r15
    inv allowed_data, rax, [rbx+PLAN_FILES]
    mov [rbx+PLAN_DATA], rax
    inv is_running, r14
    mov [rbx+PLAN_RUNNING], rax
    mov edi, 16
    call vec_new
    mov [rbx+PLAN_ALSO], rax
    mov [rbx+PLAN_REMOVE], rax
    mov [rbx+PLAN_INSTALL], rax
    cmp qword ptr [r14+APP_SOURCE], DEBIAN
    jne 8f
    inv foresee_end, [rbp+p_apt], [r14+APP_IDENT], [r14+APP_IDENT+8]
    jno 9f
    mov rax, [sim_remove]
    mov [rbx+PLAN_REMOVE], rax
    mov rax, [sim_install]
    mov [rbx+PLAN_INSTALL], rax
    call deb_load
    jno 9f
    inv refusal, [r14+APP_IDENT], [r14+APP_IDENT+8], [rbx+PLAN_REMOVE]
    test rax, rax
    jz 3f
    ststr error, rax, rdx
    no
3:  mov edi, 16
    call vec_new
    mov [rbx+PLAN_ALSO], rax
    mov rax, [rbx+PLAN_REMOVE]
    mov r12, [rax+VEC_AT]
    mov r13, [rax+VEC_LEN]
4:  test r13, r13
    jz 8f
    inv purge_takes_more, [r12], [r12+8]
    or [rbx+PLAN_PURGES], rax
    inv str_eq, [r12], [r12+8], [r14+APP_IDENT], [r14+APP_IDENT+8]
    jyes 5f
    inv vec_push_str, [rbx+PLAN_ALSO], [r12], [r12+8]
5:  add r12, 16
    dec r13
    jmp 4b
8:  mov rax, rbx
    test rax, rax
    done
9:  no

# rdi: application → rax: a list of its own files, if it is not a package
fn app_files
    mov rbx, rdi
    mov edi, 16
    call vec_new
    mov r12, rax
    cmp qword ptr [rbx+APP_SOURCE], APPIMAGE
    jne 1f
    inv vec_push_str, r12, [rbx+APP_IDENT], [rbx+APP_IDENT+8]
1:  mov r13, [rbx+APP_FILES+VEC_AT]
    mov r14, [rbx+APP_FILES+VEC_LEN]
2:  test r14, r14
    jz 9f
    inv vec_push_str, r12, [r13], [r13+8]
    add r13, 16
    dec r14
    jmp 2b
9:  mov rax, r12
    done

# rdi: list of finds, rsi: list of files that go anyway → rax: those finds that may go to the Trash and are none of the files
fn allowed_data
    mov r15, rsi
    mov rbx, [rdi+VEC_AT]
    mov r12, [rdi+VEC_LEN]
    mov edi, LEFT_BYTES
    call vec_new
    mov r14, rax
1:  test r12, r12
    jz 9f
    inv may_trash, [rbx], [rbx+8]
    jno 2f
    inv vec_has_str, r15, [rbx], [rbx+8]
    jyes 2f
    inv vec_push, r14
    mov rdi, rax
    mov rsi, rbx
    mov ecx, LEFT_BYTES/8
    rep movsq
2:  add rbx, LEFT_BYTES
    dec r12
    jmp 1b
9:  mov rax, r14
    done

# rdi, rsi: a launcher → yes if the package manager that made it will take it away: Flatpak and Snap clean up their own
fn managed
    mov r12, rdi
    mov r13, rsi
    if_starts r12, r13, "/var/lib/", 8f
    lit rdx, rcx, "flatpak"
    inv join, [data], [data+8]
    mov rcx, rdx
    inv path_under, r12, r13, rax
    done
8:  yes

# Adds what points at the application: its launchers, their icons, and links to its program.
# rdi: application, rsi: list of all, rdx: list of its files, rcx: plan
fn with_launchers, 10
    .set w_all, v0
    .set w_files, v1
    .set w_plan, v2
    .set w_mine, v3
    .set w_else, v4
    .set w_kept, v5                 # icons other applications use too
    .set w_link, v6
    .set w_linklen, v7
    mov r14, rdi
    mov [rbp+w_all], rsi
    mov [rbp+w_files], rdx
    mov [rbp+w_plan], rcx
    mov edi, 16
    call vec_new
    mov [rbp+w_mine], rax
    mov edi, 16
    call vec_new
    mov [rbp+w_else], rax
    mov rbx, [r14+APP_LAUNCHERS+VEC_AT]
    mov r12, [r14+APP_LAUNCHERS+VEC_LEN]
1:  test r12, r12
    jz 3f
    inv managed, [rbx], [rbx+8]
    jyes 2f
    inv path_under, [rbx], [rbx+8], [home], [home+8]
    mov rdi, [rbp+w_mine]
    jyes 11f
    mov rdi, [rbp+w_else]
11: inv vec_push_str, , [rbx], [rbx+8]
2:  add rbx, 16
    dec r12
    jmp 1b
3:  # launchers a package owns go with the package
    mov edi, 16
    call vec_new
    mov r15, rax
    mov rcx, [rbp+w_plan]
    mov [rcx+PLAN_SYSTEM], rax
    mov rax, [rbp+w_else]
    cmp qword ptr [rax+VEC_LEN], 0
    je 5f
    call deb_load
    inv owners, [rbp+w_else]
    mov r13, rax
    test rax, rax
    jz 5f
    mov rax, [rbp+w_else]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
4:  test r12, r12
    jz 5f
    inv map_get, r13, [rbx], [rbx+8]
    jnz 41f
    inv vec_push_str, r15, [rbx], [rbx+8]
41: add rbx, 16
    dec r12
    jmp 4b
5:  # the icons of those in the home folder, if nobody else uses them
    mov qword ptr [rbp+w_kept], 0
    xor edi, edi
    call launchers_locale
    mov rax, [rbp+w_mine]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
6:  test r12, r12
    jz 7f
    inv read_launcher, [rbx], [rbx+8]
    jz 61f
    mov r13, rax
    cmp qword ptr [r13+LAU_ICON+8], 0
    je 61f
    mov rax, [rbp+w_kept]
    test rax, rax
    jnz 62f
    inv icons_in_use, r14, [rbp+w_all]
    mov [rbp+w_kept], rax
62: inv map_get, rax, [r13+LAU_ICON], [r13+LAU_ICON+8]
    jnz 61f
    inv own_icons, [r13+LAU_ICON], [r13+LAU_ICON+8], [rbp+w_files]
61: add rbx, 16
    dec r12
    jmp 6b
7:  # links to its program
    mov edi, 16
    call vec_new
    mov r15, rax                    # its files with links followed
    mov rax, [rbp+w_files]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
71: test r12, r12
    jz 73f
    inv realpath, [rbx], [rbx+8]
    test rax, rax
    jz 72f
    inv vec_push_str, r15, rax
72: add rbx, 16
    dec r12
    jmp 71b
73: # (a program that is a link itself says nothing about its target)
    cmp qword ptr [r14+APP_FILES+VEC_LEN], 0
    je 74f
    mov rax, [r14+APP_FILES+VEC_AT]
    inv is_link, [rax], [rax+8]
    jyes 8f
74: call sb_begin
    inv sb_str, [home], [home+8]
    say_ "/.local/bin"
    call sb_end
    mov r13, rax
    mov r14, rdx
    inv read_dir, r13, r14
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
75: test r12, r12
    jz 8f
    inv join, r13, r14, [rbx], [rbx+8]
    mov [rbp+w_link], rax
    mov [rbp+w_linklen], rdx
    inv is_link, rax, rdx
    jno 77f
    inv realpath, [rbp+w_link], [rbp+w_linklen]
    test rax, rax
    jz 77f
    inv in_folders, rax, rdx, r15
    jno 77f
    inv vec_add_new, [rbp+w_files], [rbp+w_link], [rbp+w_linklen]
77: add rbx, DIR_BYTES
    dec r12
    jmp 75b
8:  mov rax, [rbp+w_mine]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
81: test r12, r12
    jz 82f
    inv vec_push_str, [rbp+w_files], [rbx], [rbx+8]
    add rbx, 16
    dec r12
    jmp 81b
82: # each once, and none that lies in a folder that goes anyway
    mov edi, 16
    call vec_new
    mov r15, rax
    mov rax, [rbp+w_files]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
83: test r12, r12
    jz 84f
    inv vec_add_new, r15, [rbx], [rbx+8]
    add rbx, 16
    dec r12
    jmp 83b
84: inv inner_out, r15
    mov rcx, [rbp+w_plan]
    mov [rcx+PLAN_FILES], rax
    done

# rdi, rsi: path, rdx: list of folders → yes if it is in one of them, or one of them itself
fn in_folders
    mov r12, rdi
    mov r13, rsi
    mov rbx, [rdx+VEC_AT]
    mov r14, [rdx+VEC_LEN]
1:  test r14, r14
    jz 9f
    inv path_under, r12, r13, [rbx], [rbx+8]
    jyes 8f
    add rbx, 16
    dec r14
    jmp 1b
8:  yes
9:  no

# rdi: application, rsi: list of all → rax: map of the icons the launchers of the others name
fn icons_in_use, 2
    mov r14, rdi
    mov rbx, [rsi+VEC_AT]
    mov r12, [rsi+VEC_LEN]
    mov edi, 200
    call map_new
    mov r15, rax
1:  test r12, r12
    jz 9f
    mov rax, [rbx]
    cmp rax, r14
    je 4f
    mov r13, [rax+APP_LAUNCHERS+VEC_AT]
    mov rcx, [rax+APP_LAUNCHERS+VEC_LEN]
    mov [rbp+v0], rcx
2:  cmp qword ptr [rbp+v0], 0
    je 4f
    inv read_launcher, [r13], [r13+8]
    jz 3f
    inv map_put, r15, [rax+LAU_ICON], [rax+LAU_ICON+8]
3:  add r13, 16
    dec qword ptr [rbp+v0]
    jmp 2b
4:  add rbx, 8
    dec r12
    jmp 1b
9:  mov rax, r15
    done

strs icon_endings, ".png", ".svg", ".xpm"
# rdi, rsi: icon of a launcher in the home folder, rdx: list: adds its files that lie there too
fn own_icons, 6
    .set i_list, v0
    mov r12, rdi
    mov r13, rsi
    mov [rbp+i_list], rdx
    cmp byte ptr [r12], '/'
    jne 1f
    # (an icon in Pictures or in a project folder is the user's)
    inv path_under, r12, r13, [home], [home+8]
    jno 9f
    mov rdi, r12
    add rdi, [home+8]
    mov rsi, r13
    sub rsi, [home+8]
    lit rdx, rcx, "/."
    call str_has
    jno 9f
    inv is_file, r12, r13
    jno 9f
    inv vec_push_str, [rbp+i_list], r12, r13
    jmp 9f
1:  inv find_byte, r12, r13, '/'
    cmp rax, -1
    jne 9f
    inv normal, r12, r13
    cmp rdx, 2
    jb 9f
    lit rdx, rcx, "icons/hicolor"
    inv join, [data], [data+8]
    mov r14, rax
    mov r15, rdx
    inv read_dir, r14, r15
    mov rbx, [rax+VEC_AT]
    mov rax, [rax+VEC_LEN]
    mov [rbp+v1], rax
2:  cmp qword ptr [rbp+v1], 0
    je 3f
    inv join, r14, r15, [rbx], [rbx+8]
    lit rcx, r8, "apps"
    inv join, rax, rdx, rcx, r8
    inv icon_files, rax, rdx, r12, r13, [rbp+i_list]
    add rbx, DIR_BYTES
    dec qword ptr [rbp+v1]
    jmp 2b
3:  lit rdx, rcx, "icons"
    inv join, [data], [data+8]
    inv icon_files, rax, rdx, r12, r13, [rbp+i_list]
9:  done
# rdi, rsi: folder, rdx, rcx: icon, r8: list
fn icon_files, 2
    mov [rbp+v0], r8
    call join
    mov r12, rax
    mov r13, rdx
    mov ebx, offset icon_endings
1:  cmp qword ptr [rbx], 0
    je 9f
    inv concat, r12, r13, [rbx], [rbx+8]
    mov r14, rax
    mov r15, rdx
    inv is_file, r14, r15
    jno 2f
    inv vec_push_str, [rbp+v0], r14, r15
2:  add rbx, 16
    jmp 1b
9:  done

# ---- whether it is open now: removing it then is allowed, but it may write its data back ----
# rdi: application → yes or no
fn is_running, 6
    .set e_dir, v0
    mov r14, rdi
    cmp qword ptr [r14+APP_SOURCE], FLATPAK
    je 6f
    lit rdi, rsi, "/proc"
    call read_dir
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
1:  test r12, r12
    jz 9f
    mov rax, [rbx]
    movzx eax, byte ptr [rax]
    sub eax, '0'
    cmp eax, 10
    jae 5f
    call sb_begin
    say_ "/proc/"
    inv sb_str, [rbx], [rbx+8]
    say_ "/exe"
    call sb_peek
    inv readlink_path, rax, rdx
    test rax, rax
    jz 2f
    mov r13, rax
    mov r15, rdx
    cmp qword ptr [r14+APP_SOURCE], APPIMAGE
    je 11f
    lea rdx, [r14+APP_PROGRAMS]
    inv in_folders, r13, r15
    jyes 8f
    jmp 5f
11: inv str_eq, r13, r15, [r14+APP_IDENT], [r14+APP_IDENT+8]
    jyes 8f
2:  cmp qword ptr [r14+APP_SOURCE], APPIMAGE
    jne 5f
    # A mounted AppImage runs from `/tmp`, but tells its programs where the file is.
    call sb_begin
    say_ "/proc/"
    inv sb_str, [rbx], [rbx+8]
    say_ "/environ"
    call sb_end
    inv read_file, rax, rdx
    test rax, rax
    jz 5f
    lea rdi, [rbp+v3]
    inv cursor_init, , rax
3:  lea rdi, [rbp+v3]
    mov dl, 0
    call next_part
    jno 5f
    mov r13, rax
    mov r15, rdx
    if_starts r13, r15, "APPIMAGE=", 4f
    jmp 3b
4:  lea rdi, [r13+9]
    lea rsi, [r15-9]
    inv str_eq, , , [r14+APP_IDENT], [r14+APP_IDENT+8]
    jyes 8f
    jmp 3b
5:  add rbx, DIR_BYTES
    dec r12
    jmp 1b
6:  call argv_begin
    arg_lit "flatpak"
    arg_lit "ps"
    arg_lit "--columns=application"
    call argv_end
    inv proc_run, rax, 0
    lea rdi, [rbp+v3]
    inv cursor_init, , [rax+PROC_OUT], [rax+PROC_OUT+8]
7:  lea rdi, [rbp+v3]
    call next_line
    jno 9f
    inv trim, rax, rdx
    inv str_eq, rax, rdx, [r14+APP_IDENT], [r14+APP_IDENT+8]
    jno 7b
8:  yes
9:  no
