# The data an application leaves in the home folder: settings, caches, saved state.
#
# Nothing records which folder belongs to which application, so folders are matched by name. A wrong match here deletes somebody's files,
# so every match carries how sure it is, and only sure ones start out ticked.
.include "macros.inc"

.section .bss
.balign 8
n_app: .skip 8
n_files: .skip 8                    # map: everything its package installed
n_exact: .skip 8                    # some data folder has one of its names to the letter, so one that is only similar is suspect
n_loose: .skip 8                    # list of its names as `normal` writes them
n_others: .skip 8                   # map: a name to the list of other applications that go by it
found: .skip 8                      # list of what was found
judge_sure: .skip 8
judge_note: .skip 16

# Folders under the data roots that belong to the desktop or to many applications at once. Never offered, whatever an app is called.
strs shared, "applications", "autostart", "backgrounds", "dconf", "desktopdirectories", "enchant", "environmentd", "flatpak", "folks", "fontconfig", "fonts", "glib20", "gnomesession", "gnomesettingsdaemon", "gnomeshell", "goa10", "gstreamer10", "gtk20", "gtk30", "gtk40", "gvfsmetadata", "icc", "icons", "keyrings", "menus", "mesashadercache", "mime", "mimeapps", "pixmaps", "pki", "pulse", "recentlyused", "session", "sounds", "systemd", "themes", "thumbnails", "tracker3", "trash", "wireplumber", "xorg", "ssh", "gnupg", "local", "config", "cache", "var", "snap", "passwordstore", "bin", "lib", "share", "state", "electron", "python", "node", "java", "desktop", "app", "settings"

# Folders that do not carry the application's name: the name, then up to two folders
strs known_folders, "firefox", ".mozilla/firefox", ".cache/mozilla/firefox", "thunderbird", ".thunderbird", ".cache/thunderbird", "code", ".vscode", ".vscode", "brave-browser", ".config/BraveSoftware/Brave-Browser", ".cache/BraveSoftware/Brave-Browser", "google-chrome-stable", ".config/google-chrome", ".cache/google-chrome", "steam", ".local/share/Steam", ".steam", "steam-launcher", ".local/share/Steam", ".steam"

strs settings_files, ".conf", ".json", ".ini", ".log"

# rdi, rsi: path, rdx: sure, rcx, r8: note: adds it, if it is there and not among them yet
fn add_left, 2
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov [rbp+v0], rcx
    mov [rbp+v1], r8
    call lexists
    jno 9f
    mov rax, [found]
    mov rbx, [rax+VEC_AT]
    mov r15, [rax+VEC_LEN]
1:  test r15, r15
    jz 2f
    inv str_eq, [rbx], [rbx+8], r12, r13
    jyes 9f
    add rbx, LEFT_BYTES
    dec r15
    jmp 1b
2:  inv vec_push, [found]
    ststr rax+LEFT_PATH, r12, r13
    mov qword ptr [rax+LEFT_SIZE], -1
    mov [rax+LEFT_SURE], r14
    mov rcx, [rbp+v0]
    mov rdx, [rbp+v1]
    ststr rax+LEFT_NOTE, rcx, rdx
9:  done

# rdi: application → rax: list of its names as `normal` writes them, without those that say nothing
fn loose_names
    mov rbx, [rdi+APP_TOKENS+VEC_AT]
    mov r12, [rdi+APP_TOKENS+VEC_LEN]
    mov edi, 16
    call vec_new
    mov r13, rax
1:  test r12, r12
    jz 9f
    inv normal, [rbx], [rbx+8]
    mov r14, rax
    mov r15, rdx
    cmp r15, 2
    jb 2f
    inv in_table, r14, r15, "offset shared"
    jyes 2f
    inv vec_add_new, r13, r14, r15
2:  add rbx, 16
    dec r12
    jmp 1b
9:  mov rax, r13
    done

# rdi: application, rsi: list of all: prepares for `judge`
fn names_init, 6
    mov r14, rdi
    mov r15, rsi
    mov [n_app], rdi
    call loose_names
    mov [n_loose], rax
    # what its package installed
    mov edi, 200
    call map_new
    mov [n_files], rax
    cmp qword ptr [r14+APP_SOURCE], DEBIAN
    jne 2f
    inv deb_files, [r14+APP_IDENT], [r14+APP_IDENT+8]
    lea rdi, [rbp+v5]
    inv cursor_init, , rax
1:  lea rdi, [rbp+v5]
    call next_line
    jno 2f
    mov rsi, rax
    inv map_put, [n_files]
    jmp 1b
2:  # the others (Flatpak applications keep to their own folder)
    mov edi, 500
    call map_new
    mov [n_others], rax
    mov rbx, [r15+VEC_AT]
    mov r12, [r15+VEC_LEN]
3:  test r12, r12
    jz 6f
    mov r13, [rbx]
    cmp qword ptr [r13+APP_SOURCE], FLATPAK
    je 5f
    inv str_eq, [r13+APP_KEY], [r13+APP_KEY+8], [r14+APP_KEY], [r14+APP_KEY+8]
    jyes 5f
    inv loose_names, r13
    mov rcx, [rax+VEC_AT]
    mov [rbp+v0], rcx
    mov rcx, [rax+VEC_LEN]
    mov [rbp+v1], rcx
4:  cmp qword ptr [rbp+v1], 0
    je 5f
    mov rax, [rbp+v0]
    inv map_put, [n_others], [rax], [rax+8]
    mov [rbp+v2], rax
    test ecx, ecx
    jz 41f
    mov edi, 16
    call vec_new
    mov rcx, [rbp+v2]
    mov [rcx], rax
41: mov rax, [rbp+v2]
    inv vec_push_str, [rax], [r13+APP_NAME], [r13+APP_NAME+8]
    add qword ptr [rbp+v0], 16
    dec qword ptr [rbp+v1]
    jmp 4b
5:  add rbx, 8
    dec r12
    jmp 3b
6:  mov qword ptr [n_exact], 0
    mov rbx, [r14+APP_TOKENS+VEC_AT]
    mov r12, [r14+APP_TOKENS+VEC_LEN]
7:  test r12, r12
    jz 9f
    inv find_byte, [rbx], [rbx+8], '/'
    cmp rax, -1
    jne 8f
    mov r13d, offset config
    call 70f
    mov r13d, offset cache
    call 70f
    mov r13d, offset data
    call 70f
    mov r13d, offset state
    call 70f
8:  add rbx, 16
    dec r12
    jmp 7b
9:  done
70: inv join, [r13], [r13+8], [rbx], [rbx+8]
    inv exists, rax, rdx
    jno 71f
    mov qword ptr [n_exact], 1
71: ret

# rdi, rsi: a name → rax: list of other applications that go by it, or 0
fn others_using
    call normal
    mov rsi, rax
    inv map_get, [n_others]
    jz 1f
    mov rax, [rax]
    test rax, rax
1:  done
# rdi: list of applications or 0 → rax, rdx: `Also used by …`, or an empty string
fn also_used
    test rdi, rdi
    jz 9f
    mov rbx, [rdi+VEC_AT]
    mov r12, [rdi+VEC_LEN]
    mov eax, 3
    cmp r12, rax
    cmova r12, rax
    xor r13d, r13d
    call sb_begin
    say_ "Also used by "
1:  test r12, r12
    jz 4f
    test r13d, r13d
    jz 2f
    say_ ", "
2:  inc r13d
    mov rax, [n_app]
    inv str_eq, [rbx], [rbx+8], [rax+APP_NAME], [rax+APP_NAME+8]
    jno 3f
    say_ "another copy of "
3:  inv sb_str, [rbx], [rbx+8]
    add rbx, 16
    dec r12
    jmp 1b
4:  call sb_end
    done
9:  mov eax, offset n_app
    xor edx, edx
    done

# rdi, rsi: a name → yes if a program of this name can be started that is not this application: `claude` in a terminal is Claude Code, so
# a folder named `claude` may well be its. (`Claude`, spelled as the application spells it, is not.)
fn another_program, 4
    mov r12, rdi
    mov r13, rsi
    mov rdi, [n_app]
    add rdi, APP_TOKENS
    inv vec_has_str, , r12, r13
    jyes 1f
    inv lower, r12, r13
    mov r12, rax
    mov r13, rdx
1:  mov rbx, [bin_dirs+VEC_AT]
    mov r14, [bin_dirs+VEC_LEN]
2:  test r14, r14
    jz 9f
    inv join, [rbx], [rbx+8], r12, r13
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    inv realpath, rax, rdx
    test rax, rax
    jz 3f
    inv its_own, rax, rdx
    jyes 3f
    inv its_own, [rbp+v0], [rbp+v1]
    jyes 3f
    lit rdi, rsi, "/usr"
    inv concat, , , [rbp+v0], [rbp+v1]
    inv its_own, rax, rdx
    jyes 3f
    yes
3:  add rbx, 16
    dec r14
    jmp 2b
9:  no
# rdi, rsi: path → yes if its package put it there, or it lies where the application starts from
fn its_own
    mov r12, rdi
    mov r13, rsi
    inv map_get, [n_files], r12, r13
    jnz 8f
    mov rax, [n_app]
    mov rbx, [rax+APP_PROGRAMS+VEC_AT]
    mov r14, [rax+APP_PROGRAMS+VEC_LEN]
1:  test r14, r14
    jz 9f
    inv path_under, r12, r13, [rbx], [rbx+8]
    jyes 8f
    add rbx, 16
    dec r14
    jmp 1b
8:  yes
9:  no

# rdi, rsi: name of a folder, rdx: 1 for one straight in the home folder, where command-line tools keep theirs: `~/.claude` belongs to
# Claude Code, not to the Claude desktop application. → yes if it is this application's; judge_sure and judge_note say how sure that is
fn judge, 4
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov qword ptr [judge_note+8], 0
    # (settings kept in one file: `~/.config/mpv.conf`)
    mov ebx, offset settings_files
1:  cmp qword ptr [rbx], 0
    je 2f
    inv str_ends, r12, r13, [rbx], [rbx+8]
    jyes 11f
    add rbx, 16
    jmp 1b
11: sub r13, [rbx+8]
2:  inv normal, r12, r13
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    inv vec_has_str, [n_loose], rax
    jno 9f
    inv others_using, r12, r13
    jz 3f
    inv also_used, rax
    ststr judge_note, rax, rdx
    mov qword ptr [judge_sure], 0
    yes
3:  # a name long enough that two unrelated programs are unlikely to share it
    cmp qword ptr [rbp+v1], 10
    jae 4f
    test r14, r14
    jnz 5f
    mov rdi, [n_app]
    add rdi, APP_TOKENS
    inv vec_has_str, , r12, r13
    jyes 4f
    cmp qword ptr [n_exact], 0
    jne 5f
4:  inv another_program, r12, r13
    jyes 5f
    mov qword ptr [judge_sure], 1
    yes
5:  mov qword ptr [judge_sure], 0
    lit rax, rdx, "Similar name: may belong to something else"
    ststr judge_note, rax, rdx
    yes
9:  no

# rdi: application, rsi: list of all applications, which may use the same folders → rax: list of its data, without sizes
fn leftovers_find, 6
    .set q_dir, v0
    .set q_owned, v2
    mov r14, rdi
    mov r15, rsi
    mov edi, LEFT_BYTES
    call vec_new
    mov [found], rax
    cmp qword ptr [r14+APP_SOURCE], FLATPAK
    je 60f
    cmp qword ptr [r14+APP_SOURCE], SNAP
    jne 1f
    lit rdi, rsi, "snap/"
    inv concat, , , [r14+APP_IDENT], [r14+APP_IDENT+8]
    mov rcx, rdx
    mov rdx, rax
    inv join, [home], [home+8]
    inv add_left, rax, rdx, 1, 0, 0
1:  inv names_init, r14, r15
    # folders that do not carry its name
    mov ebx, offset known_folders
2:  cmp qword ptr [rbx], 0
    je 3f
    lea rdi, [r14+APP_TOKENS]
    inv vec_has_str, , [rbx], [rbx+8]
    jno 21f
    inv others_using, [rbx], [rbx+8]
    mov r12, rax
    inv also_used, r12
    ststr judge_note, rax, rdx
    xor r13d, r13d
    test r12, r12
    setz r13b
    inv join, [home], [home+8], [rbx+16], [rbx+24]
    inv add_left, rax, rdx, r13, [judge_note], [judge_note+8]
    inv join, [home], [home+8], [rbx+32], [rbx+40]
    inv add_left, rax, rdx, r13, [judge_note], [judge_note+8]
21: add rbx, 48
    jmp 2b
3:  inv find_in, [config], [config+8]
    inv find_in, [cache], [cache+8]
    inv find_in, [data], [data+8]
    inv find_in, [state], [state+8]
    # dot-folders in the home folder
    inv read_dir, [home], [home+8]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
4:  test r12, r12
    jz 5f
    mov rdi, [rbx]
    mov rsi, [rbx+8]
    cmp byte ptr [rdi], '.'
    jne 41f
    inc rdi
    dec rsi
    inv judge, , , 1
    jno 41f
    inv join, [home], [home+8], [rbx], [rbx+8]
    inv add_left, rax, rdx, [judge_sure], [judge_note], [judge_note+8]
41: add rbx, DIR_BYTES
    dec r12
    jmp 4b
5:  # what starts it with the session
    lit rdx, rcx, "autostart"
    inv join, [config], [config+8]
    ststr rbp+q_dir-8, rax, rdx
    inv read_dir, rax, rdx
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
51: test r12, r12
    jz 6f
    inv has_launcher, r14, [rbx], [rbx+8]
    jno 52f
    inv join, [rbp+q_dir-8], [rbp+q_dir], [rbx], [rbx+8]
    lit rcx, r8, "Starts it when you log in"
    inv add_left, rax, rdx, 1
52: add rbx, DIR_BYTES
    dec r12
    jmp 51b
6:  # The program itself is not data, even when it lives among data folders. And what is inside something found needs no line of its own.
    mov rax, [found]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
    mov edi, LEFT_BYTES
    call vec_new
    mov r13, rax
61: test r12, r12
    jz 63f
    inv keep_left, r14, rbx
    jno 62f
    inv vec_push, r13
    mov rdi, rax
    mov rsi, rbx
    mov ecx, LEFT_BYTES/8
    rep movsq
62: add rbx, LEFT_BYTES
    dec r12
    jmp 61b
63: mov [found], r13
    inv inner_out, r13
    mov [found], rax
    mov r13, rax
    inv sort, [r13+VEC_AT], [r13+VEC_LEN], LEFT_BYTES, "offset cmp_left"
    mov rax, r13
    done
60: # Flatpak keeps everything in one place, which only this application can write to.
    xor r13d, r13d
    mov rbx, [r15+VEC_AT]
    mov r12, [r15+VEC_LEN]
64: test r12, r12
    jz 66f
    mov rcx, [rbx]
    cmp qword ptr [rcx+APP_SOURCE], FLATPAK
    jne 65f
    cmp rcx, r14
    je 65f
    inv str_eq, [rcx+APP_IDENT], [rcx+APP_IDENT+8], [r14+APP_IDENT], [r14+APP_IDENT+8]
    jno 65f
    mov rcx, [rbx]
    inv str_eq, [rcx+APP_KEY], [rcx+APP_KEY+8], [r14+APP_KEY], [r14+APP_KEY+8]
    jyes 65f
    inc r13d
65: add rbx, 8
    dec r12
    jmp 64b
66: lit rdx, rcx, ".var/app"
    inv join, [home], [home+8]
    inv join, rax, rdx, [r14+APP_IDENT], [r14+APP_IDENT+8]
    test r13d, r13d
    jnz 67f
    inv add_left, rax, rdx, 1, 0, 0
    jmp 68f
67: lit rcx, r8, "Also used by another installed copy"
    inv add_left, rax, rdx, 0
68: mov rax, [found]
    done

# Compares two finds: sure ones first, then by their paths.
leaf cmp_left
    mov rax, [rsi+LEFT_SURE]
    sub rax, [rdi+LEFT_SURE]
    jnz 1f
    jmp cmp_paths
1:  ret

# rdi: application, rsi: a find → no if it is the program itself, or part of it, or around it
fn keep_left
    mov r14, rdi
    mov r12, [rsi]
    mov r13, [rsi+8]
    mov rbx, [r14+APP_PROGRAMS+VEC_AT]
    mov r15, [r14+APP_PROGRAMS+VEC_LEN]
    call 1f
    mov rbx, [r14+APP_FILES+VEC_AT]
    mov r15, [r14+APP_FILES+VEC_LEN]
    call 1f
    cmp qword ptr [r14+APP_SOURCE], APPIMAGE
    jne 8f
    lea rbx, [r14+APP_IDENT]
    mov r15d, 1
    call 1f
8:  yes
1:  test r15, r15
    jz 2f
    inv path_under, r12, r13, [rbx], [rbx+8]
    jyes 9f
    inv path_under, [rbx], [rbx+8], r12, r13
    jyes 9f
    add rbx, 16
    dec r15
    jmp 1b
2:  ret
9:  no

# rdi: list of things that begin with a path, each VEC_EACH long → rax: the same without those inside another one of them
fn inner_out, 2
    mov r15, rdi
    mov rdi, [r15+VEC_EACH]
    call vec_new
    mov r14, rax
    mov rbx, [r15+VEC_AT]
    mov rax, [r15+VEC_LEN]
    mov [rbp+v0], rax
1:  cmp qword ptr [rbp+v0], 0
    je 9f
    mov r12, [r15+VEC_AT]
    mov r13, [r15+VEC_LEN]
2:  test r13, r13
    jz 4f
    inv path_under, [rbx], [rbx+8], [r12], [r12+8]
    jno 3f
    mov rax, [rbx+8]
    cmp rax, [r12+8]
    jne 5f
3:  add r12, [r15+VEC_EACH]
    dec r13
    jmp 2b
4:  inv vec_push, r14
    mov rdi, rax
    mov rsi, rbx
    mov rcx, [r15+VEC_EACH]
    rep movsb
5:  add rbx, [r15+VEC_EACH]
    dec qword ptr [rbp+v0]
    jmp 1b
9:  mov rax, r14
    done

# rdi: application, rsi, rdx: name of a file → yes if one of its launchers is called that
fn has_launcher
    mov r12, rsi
    mov r13, rdx
    mov rbx, [rdi+APP_LAUNCHERS+VEC_AT]
    mov r14, [rdi+APP_LAUNCHERS+VEC_LEN]
1:  test r14, r14
    jz 9f
    inv path_name, [rbx], [rbx+8]
    mov rcx, rdx
    inv str_eq, r12, r13, rax
    jyes 8f
    add rbx, 16
    dec r14
    jmp 1b
8:  yes
9:  no

# rdi, rsi: one of the folders data is kept in: adds what in it is the application's
fn find_in, 6
    mov r12, rdi
    mov r13, rsi
    call read_dir
    mov rbx, [rax+VEC_AT]
    mov r15, [rax+VEC_LEN]
1:  test r15, r15
    jz 9f
    inv judge, [rbx], [rbx+8], 0
    jno 2f
    inv join, r12, r13, [rbx], [rbx+8]
    inv add_left, rax, rdx, [judge_sure], [judge_note], [judge_note+8]
    jmp 8f
2:  # One level down, for `~/.config/Vendor/Application`.
    cmp qword ptr [rbx+DIR_KIND], 8
    je 8f
    mov rsi, [rbx]
    mov rcx, [rbx+8]
    xor edx, edx
3:  xor eax, eax
    cmp byte ptr [rsi+rcx-1], '.'
    sete al
    add edx, eax
    dec rcx
    jnz 3b
    cmp edx, 2
    jae 8f
    inv others_using, [rbx], [rbx+8]
    jnz 8f
    inv normal, [rbx], [rbx+8]
    inv in_table, rax, rdx, "offset shared"
    jyes 8f
    inv join, r12, r13, [rbx], [rbx+8]
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    inv is_dir, rax, rdx
    jno 8f
    inv read_dir, [rbp+v0], [rbp+v1]
    mov rcx, [rax+VEC_AT]
    mov [rbp+v2], rcx
    mov r14, [rax+VEC_LEN]
4:  test r14, r14
    jz 8f
    mov rax, [rbp+v2]
    cmp qword ptr [rax+DIR_KIND], 8
    je 5f
    inv normal, [rax], [rax+8]
    cmp rdx, 4
    jb 5f
    mov rax, [rbp+v2]
    inv judge, [rax], [rax+8], 0
    jno 5f
    mov rax, [rbp+v2]
    inv join, [rbp+v0], [rbp+v1], [rax], [rax+8]
    mov [rbp+v3], rax
    mov [rbp+v4], rdx
    inv is_dir, rax, rdx
    jno 5f
    call sb_begin
    say_ "Inside a folder named “"
    inv sb_str, [rbx], [rbx+8]
    say_ "”"
    call sb_end
    mov rcx, rax
    mov r8, rdx
    inv add_left, [rbp+v3], [rbp+v4], 0
5:  add qword ptr [rbp+v2], DIR_BYTES
    dec r14
    jmp 4b
8:  add rbx, DIR_BYTES
    dec r15
    jmp 1b
9:  done

# rdi, rsi: path → yes if it is somewhere application data lives, and not one of those places itself. Checked again right before anything
# is moved to the Trash, whatever the plan says.
fn may_trash, 14
    .set t_roots, v13               # six folders
    .set t_in, v0
    mov r12, rdi
    mov r13, rsi
    mov [rbp+v1], r12
    # no `.` or `..` on the way
    test r13, r13
    jz 9f
    cmp byte ptr [r12], '/'
    jne 9f
    if_has r12, r13, "/../", 9f
    if_has r12, r13, "/./", 9f
    if_ends r12, r13, "/..", 9f
    if_ends r12, r13, "/.", 9f
    ldstr rax, rdx, config
    ststr rbp+t_roots, rax, rdx
    ldstr rax, rdx, cache
    ststr rbp+t_roots+16, rax, rdx
    ldstr rax, rdx, data
    ststr rbp+t_roots+32, rax, rdx
    ldstr rax, rdx, state
    ststr rbp+t_roots+48, rax, rdx
    lit rdx, rcx, ".var/app"
    inv join, [home], [home+8]
    ststr rbp+t_roots+64, rax, rdx
    lit rdx, rcx, "snap"
    inv join, [home], [home+8]
    ststr rbp+t_roots+80, rax, rdx
    mov qword ptr [rbp+t_in], 0
    lea rbx, [rbp+t_roots]
    mov r14d, 6
1:  inv path_under, [rbx], [rbx+8], r12, r13
    jyes 9f
    inv path_under, r12, r13, [rbx], [rbx+8]
    or [rbp+t_in], rax
    add rbx, 16
    dec r14d
    jnz 1b
    # what it is called, without a point in front
    inv path_name, r12, r13
2:  test rdx, rdx
    jz 9f
    cmp byte ptr [rax], '.'
    jne 3f
    inc rax
    dec rdx
    jmp 2b
3:  inv normal, rax, rdx
    inv in_table, rax, rdx, "offset shared"
    mov r15, rax
    cmp qword ptr [rbp+t_in], 0
    je 6f
    test r15, r15
    jz 8f
    # one of the shared names: only deeper down
    inv path_parent, r12, r13
    mov r12, rax
    mov r13, rdx
    lea rbx, [rbp+t_roots]
    mov r14d, 6
4:  inv str_eq, r12, r13, [rbx], [rbx+8]
    jyes 9f
    add rbx, 16
    dec r14d
    jnz 4b
    jmp 8f
6:  test r15, r15
    jnz 9f
    inv path_under, r12, r13, [home], [home+8]
    jno 9f
    mov rax, [home+8]
    cmp r13, rax
    jbe 9f
    cmp byte ptr [r12+rax+1], '.'
    jne 9f
8:  yes
9:  no
