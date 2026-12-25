# Puts one list together from every source, with each application in it once however many launchers it has.
.include "macros.inc"

.section .bss
.balign 8
.globl launchers, app_map
launchers: .skip VEC_SIZE           # places of launchers: those of the menu, then those another one hides
app_map: .skip 8                    # the applications, by key

# Programs that only run something else: a launcher starting one of these is not an application of theirs.
strs runners, "sh", "bash", "dash", "python", "python3", "perl", "node", "java", "gjs", "wine", "electron", "xdg-open", "gtk-launch", "gio", "pkexec", "sudo"

# rdi: map, rsi, rdx: key, rcx: source → rax: a new application under this key
fn new_app
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    call map_put
    mov r15, rax
    mov edi, APP_BYTES
    call alloc
    mov [r15], rax
    ststr rax+APP_KEY, r12, r13
    mov [rax+APP_SOURCE], r14
    mov qword ptr [rax+APP_SIZE], -1
    mov qword ptr [rax+APP_CHANGED], -1
    mov ecx, 16
    mov [rax+APP_FILES+VEC_EACH], rcx
    mov [rax+APP_LAUNCHERS+VEC_EACH], rcx
    mov [rax+APP_PROGRAMS+VEC_EACH], rcx
    mov [rax+APP_TOKENS+VEC_EACH], rcx
    done

# Reads every launcher, and finds the program behind each.
fn collect_launchers, 2
    call launchers_locale
    mov edi, 16
    call vec_new
    mov r14, rax
    mov rbx, [data_dirs+VEC_AT]
    mov r12, [data_dirs+VEC_LEN]
1:  lit rdx, rcx, "applications"
    inv join, [rbx], [rbx+8]
    inv launcher_files, rax, rdx, r14
    add rbx, 16
    dec r12
    jnz 1b
    inv vec_init, "offset launchers", 8
    mov edi, 8
    call vec_new
    mov r15, rax                    # the hidden ones
    mov edi, 300
    call map_new
    mov [rbp+v0], rax
    mov rbx, [r14+VEC_AT]
    mov r12, [r14+VEC_LEN]
2:  test r12, r12
    jz 5f
    inv read_launcher, [rbx], [rbx+8]
    jz 4f
    mov r13, rax
    inv launcher_program, r13
    jz 3f
    ststr r13+LAU_PROGRAM, rax, rdx
    inv realpath, rax, rdx
    ststr r13+LAU_REAL, rax, rdx
3:  inv map_put, [rbp+v0], [r13+LAU_ID], [r13+LAU_ID+8]
    mov edi, offset launchers
    test ecx, ecx
    cmovz rdi, r15
    inv vec_push_q, , r13
4:  add rbx, 16
    dec r12
    jmp 2b
5:  mov rbx, [r15+VEC_AT]
    mov r12, [r15+VEC_LEN]
6:  test r12, r12
    jz 9f
    inv vec_push_q, "offset launchers", [rbx]
    add rbx, 8
    dec r12
    jmp 6b
9:  done

# rdi: list of AppImages → rax: sorted list of the paths whose owners tell which package a launcher belongs to
fn paths_to_ask
    mov r15, rdi
    mov edi, 16
    call vec_new
    mov r14, rax
    mov rbx, [r15+VEC_AT]
    mov r12, [r15+VEC_LEN]
1:  test r12, r12
    jz 2f
    inv ask_too, r14, [rbx], [rbx+8]
    add rbx, 16
    dec r12
    jmp 1b
2:  mov rbx, [launchers+VEC_AT]
    mov r12, [launchers+VEC_LEN]
3:  test r12, r12
    jz 4f
    mov r13, [rbx]
    inv launcher_origin, r13
    inv ask_too, r14, rax
    inv ask_too, r14, [r13+LAU_REAL], [r13+LAU_REAL+8]
    inv ask_too, r14, [r13+LAU_PROGRAM], [r13+LAU_PROGRAM+8]
    add rbx, 8
    dec r12
    jmp 3b
4:  inv vec_sort_strs, r14
    inv vec_dedup_strs, r14
    mov rax, r14
    done
# rdi: list, rsi, rdx: path: adds it and its twin, unless it lies in the home folder
fn ask_too
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    test r13, r13
    jz 9f
    inv path_under, r12, r13, [home], [home+8]
    jyes 9f
    inv vec_push_str, rbx, r12, r13
    inv twin, r12, r13
    jz 9f
    inv vec_push_str, rbx, rax
9:  done

# → rax: list of the places of all applications, in the order they are shown in
fn scan, 2
    mov edi, 300
    call map_new
    mov [app_map], rax
    call collect_launchers
    call appimages_find
    mov r15, rax
    inv paths_to_ask, r15
    inv installed_init, rax
    lit rdi, rsi, "org.gnome.desktop.interface"
    call settings
    mov rdi, rax
    mov rsi, rdx
    lit rdx, rcx, "icon-theme"
    call setting
    inv icons_new, rax, rdx
    inv flatpak_list, [app_map]
    inv snap_list, [app_map]
    mov rbx, [launchers+VEC_AT]
    mov r12, [launchers+VEC_LEN]
1:  test r12, r12
    jz 2f
    inv place_launcher, [rbx]
    add rbx, 8
    dec r12
    jmp 1b
2:  mov rbx, [r15+VEC_AT]
    mov r12, [r15+VEC_LEN]
3:  test r12, r12
    jz 4f
    # one that a package installed is that package's program
    inv installed_owner, [rbx], [rbx+8]
    jnz 31f
    inv add_image, [rbx], [rbx+8]
31: add rbx, 16
    dec r12
    jmp 3b
4:  mov rbx, [commands+VEC_AT]
    mov r12, [commands+VEC_LEN]
5:  test r12, r12
    jz 6f
    inv package_key, [rbx], [rbx+8]
    mov rsi, rax
    inv map_get, [app_map]
    jnz 51f
    inv add_debian, [rbx], [rbx+8]
    mov qword ptr [rax+APP_CLI], 1
51: add rbx, 16
    dec r12
    jmp 5b
6:  mov edi, 8
    call vec_new
    mov r14, rax
    inv map_each, [app_map], "offset finish_app", r14
    call icons_keep
    inv sort, [r14+VEC_AT], [r14+VEC_LEN], 8, "offset cmp_apps"
    mov rax, r14
    done
fn cmp_apps
    mov rbx, [rdi]
    mov r12, [rsi]
    inv str_cmp, [rbx+APP_LOWER], [rbx+APP_LOWER+8], [r12+APP_LOWER], [r12+APP_LOWER+8]
    test eax, eax
    jnz 9f
    mov rax, [rbx+APP_SOURCE]
    sub rax, [r12+APP_SOURCE]
    jnz 9f
    inv str_cmp, [rbx+APP_KEY], [rbx+APP_KEY+8], [r12+APP_KEY], [r12+APP_KEY+8]
9:  done

# rdi, rsi: package → rax, rdx: its key
fn package_key
    mov rdx, rdi
    mov rcx, rsi
    lit rdi, rsi, "deb:"
    call concat
    done
# rdi, rsi: package → rax: a new application for it
fn add_debian
    mov r12, rdi
    mov r13, rsi
    call package_key
    inv new_app, [app_map], rax, , DEBIAN
    mov rbx, rax
    ststr rbx+APP_NAME, r12, r13
    ststr rbx+APP_IDENT, r12, r13
    lea rdi, [rbx+APP_TOKENS]
    inv vec_push_str, , r12, r13
    inv installed_facts, r12, r13
    mov r14, rax
    ldstr rax, rdx, r14+FACT_SUMMARY
    ststr rbx+APP_SUMMARY, rax, rdx
    ldstr rax, rdx, r14+FACT_VERSION
    ststr rbx+APP_VERSION, rax, rdx
    ldstr rax, rdx, r14+FACT_LOCKED
    ststr rbx+APP_LOCKED, rax, rdx
    mov rax, [r14+FACT_SIZE]
    mov [rbx+APP_SIZE], rax
    mov rax, [r14+FACT_CHANGED]
    mov [rbx+APP_CHANGED], rax
    mov rax, rbx
    done

# rdi, rsi: an AppImage → rax: its application, added if this is the first time it is seen
fn add_image, 2
    mov r12, rdi
    mov r13, rsi
    mov rdx, rdi
    mov rcx, rsi
    lit rdi, rsi, "appimage:"
    call concat
    mov r14, rax
    mov r15, rdx
    inv map_get, [app_map], r14, r15
    jz 1f
    mov rax, [rax]
    done
1:  inv new_app, [app_map], r14, r15, APPIMAGE
    mov rbx, rax
    ststr rbx+APP_IDENT, r12, r13
    inv image_title, r12, r13
    ststr rbx+APP_NAME, rax, rdx
    inv disk_usage, r12, r13
    mov [rbx+APP_SIZE], rax
    inv mtime, r12, r13
    mov [rbx+APP_CHANGED], rax
    inv outside, r12, r13
    ststr rbx+APP_LOCKED, rax, rdx
    mov rax, rbx
    done

# rdi, rsi: path → rax, rdx: why it cannot be deleted, or 0. Only what lies in the home folder is the user's to delete.
fn outside
    mov r12, rdi
    mov r13, rsi
    inv path_under, r12, r13, [home], [home+8]
    jyes 1f
    call sb_begin
    inv sb_str, r12, r13
    say_ " belongs to the system administrator, and no package manager knows it."
    call sb_end
    test rax, rax
    done
1:  no

# rdi: launcher: puts it with the application it starts
fn place_launcher, 2
    mov r12, rdi
    call belongs_to
    jz 9f
    mov rbx, rax
    lea rdi, [rbx+APP_LAUNCHERS]
    inv vec_add_new, , [r12+LAU_PATH], [r12+LAU_PATH+8]
    cmp qword ptr [r12+LAU_VISIBLE], 0
    je 1f
    cmp qword ptr [r12+LAU_TERMINAL], 0
    jne 1f
    cmp qword ptr [r12+LAU_PROGRAM+8], 0
    je 1f
    mov qword ptr [rbx+APP_SCALABLE], 1
1:  # Flatpak and Snap already told us all there is to know about names.
    cmp qword ptr [rbx+APP_SOURCE], FLATPAK
    je 5f
    mov r13, [r12+LAU_ID]
    mov r14, [r12+LAU_ID+8]
    inv app_identifier, rbx
    lit rcx, r8, "_"
    inv concat, rax, rdx, rcx, r8
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
2:  inv str_starts, r13, r14, [rbp+v0], [rbp+v1]
    jno 3f
    add r13, [rbp+v1]
    sub r14, [rbp+v1]
    jmp 2b
3:  lea rdi, [rbx+APP_TOKENS]
    inv vec_push_str, , r13, r14
    cmp qword ptr [r12+LAU_CLASS+8], 0
    je 31f
    lea rdi, [rbx+APP_TOKENS]
    inv vec_push_str, , [r12+LAU_CLASS], [r12+LAU_CLASS+8]
31: cmp qword ptr [r12+LAU_PROGRAM+8], 0
    je 5f
    inv image_name, [r12+LAU_PROGRAM], [r12+LAU_PROGRAM+8]
    jyes 32f
    inv path_name, [r12+LAU_PROGRAM], [r12+LAU_PROGRAM+8]
    jmp 33f
32: inv path_stem, [r12+LAU_PROGRAM], [r12+LAU_PROGRAM+8]
33: mov r13, rax
    mov r14, rdx
    inv in_table, r13, r14, "offset runners"
    jyes 4f
    lea rdi, [rbx+APP_TOKENS]
    inv vec_push_str, , r13, r14
4:  cmp qword ptr [r12+LAU_REAL], 0
    je 5f
    inv running_from, [r12+LAU_REAL], [r12+LAU_REAL+8]
    jz 5f
    mov rsi, rax
    lea rdi, [rbx+APP_PROGRAMS]
    call vec_push_str
5:  # the best launcher gives it its name
    mov r13, [rbx+APP_NAMED]
    test r13, r13
    jz 8f
    mov rax, [r12+LAU_VISIBLE]
    cmp rax, [r13+LAU_VISIBLE]
    jb 9f
    ja 8f
    inv launcher_fits, r12, rbx
    mov r14, rax
    inv launcher_fits, r13, rbx
    cmp r14, rax
    jb 9f
    ja 8f
    mov rax, [r12+LAU_NAME+8]
    cmp rax, [r13+LAU_NAME+8]
    jae 9f
8:  mov [rbx+APP_NAMED], r12
9:  done

# rdi: launcher, rsi: application → yes if the launcher is named after it
fn launcher_fits, 2
    mov rbx, rdi
    mov r12, [rsi+APP_KEY]
    mov r13, [rsi+APP_KEY+8]
    mov rcx, r13
1:  test rcx, rcx
    jz 2f
    cmp byte ptr [r12+rcx-1], ':'
    je 2f
    cmp byte ptr [r12+rcx-1], '/'
    je 2f
    dec rcx
    jmp 1b
2:  add r12, rcx
    sub r13, rcx
    inv normal, [rbx+LAU_ID], [rbx+LAU_ID+8]
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    inv normal, r12, r13
    mov rcx, rdx
    inv str_has, [rbp+v0], [rbp+v1], rax
    done

# rdi: application → rax, rdx: the name its package manager knows it by, or its path
leaf app_identifier
    ldstr rax, rdx, rdi+APP_IDENT
    test rdx, rdx
    jnz 1f
    cmp qword ptr [rdi+APP_FILES+VEC_LEN], 0
    je 2f
    mov rcx, [rdi+APP_FILES+VEC_AT]
    ldstr rax, rdx, rcx
    ret
2:  cmp qword ptr [rdi+APP_LAUNCHERS+VEC_LEN], 0
    je 1f
    mov rcx, [rdi+APP_LAUNCHERS+VEC_AT]
    ldstr rax, rdx, rcx
1:  ret

# rdi: launcher → rax: the application it starts, added to the list if this is the first time it is seen; or 0
fn belongs_to, 6
    .set b_words, v0
    .set b_count, v1
    .set b_id, v3
    mov rbx, rdi
    call launcher_command
    mov [rbp+b_words], rax
    mov [rbp+b_count], rdx
    # a Flatpak
    ldstr rax, rdx, rbx+LAU_FLATPAK
    ststr rbp+b_id, rax, rdx
    test rdx, rdx
    jnz 3f
    cmp qword ptr [rbp+b_count], 2
    jb 5f
    mov r12, [rbp+b_words]
    if_ends [r12], [r12+8], "flatpak", 1f
    jmp 5f
1:  if_is [r12+16], [r12+24], "run", 2f
    jmp 5f
2:  mov r13, [rbp+b_count]
    sub r13, 2
    add r12, 32
21: test r13, r13
    jz 5f
    mov rax, [r12]
    cmp qword ptr [r12+8], 0
    je 22f
    cmp byte ptr [rax], '-'
    jne 23f
22: add r12, 16
    dec r13
    jmp 21b
23: ldstr rax, rdx, r12
    ststr rbp+b_id, rax, rdx
3:  # (the user's own installation comes first, as it does in the menu)
    lit rdi, rsi, "flatpak:user:"
    inv flatpak_of, , , [rbp+b_id], [rbp+b_id+8]
    jnz 9f
    lit rdi, rsi, "flatpak:system:"
    inv flatpak_of, , , [rbp+b_id], [rbp+b_id+8]
    jnz 9f
    jmp 8f
5:  cmp qword ptr [rbx+LAU_SNAP+8], 0
    je 6f
    lit rdi, rsi, "snap:"
    inv concat, , , [rbx+LAU_SNAP], [rbx+LAU_SNAP+8]
    mov rsi, rax
    inv map_get, [app_map]
    jz 9f
    mov rax, [rax]
    test rax, rax
    jmp 9f
6:  # a package
    inv launcher_origin, rbx
    inv installed_owner, rax, rdx
    jnz 7f
    cmp qword ptr [rbx+LAU_PROGRAM+8], 0
    je 65f
    cmp qword ptr [rbx+LAU_REAL], 0
    je 61f
    inv installed_owner, [rbx+LAU_REAL], [rbx+LAU_REAL+8]
    jnz 62f
61: inv installed_owner, [rbx+LAU_PROGRAM], [rbx+LAU_PROGRAM+8]
    jz 65f
62: mov r15, rax
    inv path_name, [rbx+LAU_PROGRAM], [rbx+LAU_PROGRAM+8]
    inv in_table, rax, rdx, "offset runners"
    jyes 65f
    # `steam steam://rungameid/1` is a game, not Steam; `brave --app-id=…` is a web page, not Brave.
    mov r12, [rbp+b_words]
    mov r13, [rbp+b_count]
63: dec r13
    jle 64f
    add r12, 16
    if_has [r12], [r12+8], "://", 65f
    if_starts [r12], [r12+8], "/", 65f
    if_starts [r12], [r12+8], "--app=", 65f
    if_starts [r12], [r12+8], "--app-id", 65f
    jmp 63b
64: mov rax, r15
7:  mov r15, rax
    inv package_key, [r15], [r15+8]
    mov rsi, rax
    inv map_get, [app_map]
    jz 71f
    mov rax, [rax]
    test rax, rax
    jmp 9f
71: cmp qword ptr [rbx+LAU_VISIBLE], 0
    je 91f
    inv add_debian, [r15], [r15+8]
    test rax, rax
    jmp 9f
65: # an AppImage
    cmp qword ptr [rbx+LAU_REAL], 0
    je 8f
    inv image_name, [rbx+LAU_REAL], [rbx+LAU_REAL+8]
    jno 8f
    inv is_appimage, [rbx+LAU_REAL], [rbx+LAU_REAL+8]
    jno 8f
    inv add_image, [rbx+LAU_REAL], [rbx+LAU_REAL+8]
    test rax, rax
    jmp 9f
8:  inv add_manual, rbx, [rbp+b_words], [rbp+b_count]
9:  done
91: no

# rdi, rsi: `flatpak:user:`, rdx, rcx: id → rax: the application, or 0
fn flatpak_of, 6
    .set y_first, v0
    .set y_len, v1
    .set y_best, v2
    call concat
    lit rcx, r8, ":"
    inv concat, rax, rdx, rcx, r8
    mov [rbp+y_first], rax
    mov [rbp+y_len], rdx
    mov qword ptr [rbp+y_best], 0
    mov rax, [app_map]
    mov rbx, [rax+16]
    mov r12, [rax]
    inc r12
1:  cmp qword ptr [rbx+16], 0
    je 3f
    inv str_starts, [rbx], [rbx+8], [rbp+y_first], [rbp+y_len]
    jno 3f
    mov r13, [rbx+24]
    mov rax, [rbp+y_best]
    test rax, rax
    jz 2f
    inv str_cmp, [r13+APP_KEY], [r13+APP_KEY+8], [rax+APP_KEY], [rax+APP_KEY+8]
    test eax, eax
    jns 3f
2:  mov [rbp+y_best], r13
3:  add rbx, 32
    dec r12
    jnz 1b
    mov rax, [rbp+y_best]
    test rax, rax
    done

# rdi: launcher, rsi: words of its command, rdx: how many → rax: a program unpacked by hand, or a launcher with nothing behind it; or 0
fn add_manual, 6
    .set m_files, v0
    .set m_note, v2
    .set m_locked, v4
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov qword ptr [rbp+m_note+8], 0
    mov qword ptr [rbp+m_locked+8], 0
    mov edi, 16
    call vec_new
    mov r15, rax
    cmp qword ptr [rbx+LAU_PROGRAM+8], 0
    jne 2f
    lit rax, rdx, "Its program is gone. Only the launcher is left."
    ststr rbp+m_note, rax, rdx
    # (and the link to it, if that is what stopped working)
    test r13, r13
    jz 5f
    inv is_link, [r12], [r12+8]
    jno 5f
    lit rdx, rcx, ".local/bin"
    inv join, [home], [home+8]
    mov r13, rax
    mov r14, rdx
    inv path_parent, [r12], [r12+8]
    inv str_eq, rax, rdx, r13, r14
    jno 5f
    inv vec_push_str, r15, [r12], [r12+8]
    jmp 5f
2:  cmp qword ptr [rbx+LAU_REAL], 0
    je 3f
    inv program_files, rbx, r15
    jno 3f
    mov r12, [r15+VEC_AT]
    mov r13, [r15+VEC_LEN]
21: test r13, r13
    jz 5f
    inv outside, [r12], [r12+8]
    jnz 22f
    add r12, 16
    dec r13
    jmp 21b
22: ststr rbp+m_locked, rax, rdx
    jmp 5f
3:  mov qword ptr [r15+VEC_LEN], 0
    call sb_begin
    say_ "A shortcut. Only the launcher is removed; "
    inv sb_tilde, [rbx+LAU_PROGRAM], [rbx+LAU_PROGRAM+8]
    say_ " stays."
    call sb_end
    ststr rbp+m_note, rax, rdx
5:  ldstr rdx, rcx, rbx+LAU_ID
    cmp qword ptr [r15+VEC_LEN], 0
    je 6f
    mov rax, [r15+VEC_AT]
    ldstr rdx, rcx, rax
6:  lit rdi, rsi, "manual:"
    call concat
    mov r12, rax
    mov r13, rdx
    inv map_get, [app_map], r12, r13
    jz 7f
    mov rax, [rax]
    test rax, rax
    done
7:  cmp qword ptr [rbx+LAU_VISIBLE], 0
    je 9f
    inv new_app, [app_map], r12, r13, MANUAL
    mov r14, rax
    ldstr rax, rdx, rbp+m_note
    ststr r14+APP_NOTE, rax, rdx
    ldstr rax, rdx, rbp+m_locked
    ststr r14+APP_LOCKED, rax, rdx
    ldstr rdi, rsi, rbx+LAU_PATH
    cmp qword ptr [r15+VEC_LEN], 0
    je 8f
    mov rax, [r15+VEC_AT]
    ldstr rdi, rsi, rax
8:  call mtime
    mov [r14+APP_CHANGED], rax
    mov rcx, [r15+VEC_AT]
    mov [r14+APP_FILES+VEC_AT], rcx
    mov rcx, [r15+VEC_LEN]
    mov [r14+APP_FILES+VEC_LEN], rcx
    mov rcx, [r15+VEC_CAP]
    mov [r14+APP_FILES+VEC_CAP], rcx
    mov rax, r14
    test rax, rax
    done
9:  no

# rdi, rsi: a program without links → rax, rdx: where a process of it would have been started from, or 0
fn running_from
    mov r12, rdi
    mov r13, rsi
    if_starts r12, r13, "/opt/", 1f
    if_starts r12, r13, "/usr/lib/", 1f
    if_starts r12, r13, "/usr/share/", 1f
    jmp 5f
1:  # `/opt/Foo/bin/foo` runs helpers from all over `/opt/Foo`; a program in `/usr/bin` stands alone.
    inv path_parent, r12, r13
    mov r13, rdx
    # three folders deep at most
    xor ecx, ecx                    # parts seen
    xor edx, edx
2:  cmp rdx, r13
    jae 5f
    cmp byte ptr [r12+rdx], '/'
    jne 3f
    inc ecx
    cmp ecx, 4
    je 4f
3:  inc rdx
    jmp 2b
4:  mov r13, rdx
5:  # not one of those that only run something else
    inv path_name, r12, r13
    mov r14, rax
    mov r15, rdx
    mov ebx, offset runners
6:  cmp qword ptr [rbx], 0
    je 8f
    inv str_starts, r14, r15, [rbx], [rbx+8]
    jyes 9f
    add rbx, 16
    jmp 6b
8:  mov rax, r12
    mov rdx, r13
    test rax, rax
    done
9:  no

strs own_folders, ".local/opt", ".local/lib", ".local", "Applications", "Apps", "opt"
strs own_bins, ".local/bin", "bin", "Applications", "Apps"

# rdi: launcher, rsi: list: adds the files that make up a program installed by hand → no when it is only borrowed from somewhere the
# user works
fn program_files, 6
    .set g_list, v0
    .set g_names, v1
    mov rbx, rdi
    mov [rbp+g_list], rsi
    inv path_name, [rbx+LAU_PROGRAM], [rbx+LAU_PROGRAM+8]
    mov r12, rax
    mov r13, rdx
    inv in_table, r12, r13, "offset runners"
    jyes 9f
    mov edi, 16
    call vec_new
    mov [rbp+g_names], rax
    inv add_normal, rax, r12, r13
    inv add_normal, [rbp+g_names], [rbx+LAU_ID], [rbx+LAU_ID+8]
    inv add_normal, [rbp+g_names], [rbx+LAU_NAME], [rbx+LAU_NAME+8]
    inv add_normal, [rbp+g_names], [rbx+LAU_CLASS], [rbx+LAU_CLASS+8]
    # (the last part of `org.example.App`)
    mov r12, [rbx+LAU_ID]
    mov r13, [rbx+LAU_ID+8]
    inv find_last, r12, r13, '.'
    lea rsi, [r12+rax+1]
    mov rdx, r13
    sub rdx, rax
    dec rdx
    inv add_normal, [rbp+g_names]
    inv in_container, rbx, [data], [data+8], [rbp+g_names], [rbp+g_list]
    jyes 8f
    mov r12d, offset own_folders
1:  cmp qword ptr [r12], 0
    je 2f
    inv join, [home], [home+8], [r12], [r12+8]
    mov rsi, rax
    inv in_container, rbx, , , [rbp+g_names], [rbp+g_list]
    jyes 8f
    add r12, 16
    jmp 1b
2:  inv in_container, rbx, [home], [home+8], [rbp+g_names], [rbp+g_list]
    jyes 8f
    lit rsi, rdx, "/opt"
    inv in_container, rbx, , , [rbp+g_names], [rbp+g_list]
    jyes 8f
    mov r12, [rbx+LAU_PROGRAM]
    mov r13, [rbx+LAU_PROGRAM+8]
    inv path_under, r12, r13, [home], [home+8]
    jyes 3f
    if_starts r12, r13, "/opt/", 7f
    if_starts r12, r13, "/usr/local/", 7f
    jmp 9f
3:  # A single file, in a folder meant for programs. If it is a link, only the link: its target is somebody's work.
    inv path_parent, r12, r13
    mov r14, rax
    mov r15, rdx
    mov ebx, offset own_bins
4:  cmp qword ptr [rbx], 0
    je 9f
    inv join, [home], [home+8], [rbx], [rbx+8]
    inv str_eq, rax, rdx, r14, r15
    jyes 7f
    add rbx, 16
    jmp 4b
7:  inv vec_push_str, [rbp+g_list], r12, r13
8:  yes
9:  no
# rdi: list, rsi, rdx: a name: adds it as `normal` writes it, if that leaves enough of it to tell something
fn add_normal
    mov rbx, rdi
    inv normal, rsi, rdx
    cmp rdx, 2
    jbe 1f
    inv vec_push_str, rbx, rax
1:  done
# rdi: launcher, rsi, rdx: folder, rcx: names, r8: list → yes if the program is in a folder of its own there; adds it
fn in_container, 6
    .set n_names, v0
    .set n_list, v1
    .set n_own, v2
    .set n_ownlen, v3
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov [rbp+n_names], rcx
    mov [rbp+n_list], r8
    mov r14, [rbx+LAU_REAL]
    mov r15, [rbx+LAU_REAL+8]
    inv path_under, r14, r15, r12, r13
    jno 9f
    cmp r15, r13
    je 9f
    # its first part below the folder, if something is in that
    lea r14, [r14+r13+1]
    sub r15, r13
    dec r15
    inv find_byte, r14, r15, '/'
    test rax, rax
    jle 9f
    mov r15, rax
    mov rdi, r14
    mov rsi, r15
    lit rdx, rcx, ".app"
    call str_ends
    mov rsi, r15
    jno 1f
    sub rsi, 4
1:  inv normal, r14
    cmp rdx, 2
    jbe 9f
    mov [rbp+n_own], rax
    mov [rbp+n_ownlen], rdx
    # The folder has to be named after the program: `~/zed.app/bin/zed` is one, `~/Projects/tool/run.sh` is not.
    push rbx
    push r12
    mov rax, [rbp+n_names]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
2:  test r12, r12
    jz 3f
    inv str_starts, [rbx], [rbx+8], [rbp+n_own], [rbp+n_ownlen]
    jyes 3f
    inv str_starts, [rbp+n_own], [rbp+n_ownlen], [rbx], [rbx+8]
    jyes 3f
    add rbx, 16
    dec r12
    jmp 2b
3:  mov rax, r12
    pop r12
    pop rbx
    test rax, rax
    jz 9f
    inv join, r12, r13, r14, r15
    mov r14, rax
    mov r15, rdx
    inv vec_push_str, [rbp+n_list], r14, r15
    mov r12, [rbx+LAU_PROGRAM]
    mov r13, [rbx+LAU_PROGRAM+8]
    inv is_link, r12, r13
    jno 8f
    inv path_under, r12, r13, [home], [home+8]
    jno 8f
    inv path_under, r12, r13, r14, r15
    jyes 8f
    inv vec_push_str, [rbp+n_list], r12, r13
8:  yes
9:  no

# rdi: slot of the map, rsi: list of applications: fills in what depends on everything being in its place, and adds it to the list.
fn finish_app
    mov rbx, [rdi+24]
    mov r15, rsi
    mov r12, [rbx+APP_NAMED]
    test r12, r12
    jz 3f
    cmp qword ptr [rbx+APP_SCALABLE], 0
    je 1f
    mov rax, [r12+LAU_PERCENT]
    mov [rbx+APP_PERCENT], rax
    mov rax, [r12+LAU_REACH]
    mov [rbx+APP_REACH], rax
1:  xor r13d, r13d                  # its launcher knows better than its package manager
    cmp qword ptr [rbx+APP_SOURCE], FLATPAK
    je 11f
    cmp qword ptr [rbx+APP_SOURCE], SNAP
    je 11f
    mov r13d, 1
    jmp 12f
11: cmp qword ptr [rbx+APP_NAME+8], 0
    jne 13f
12: ldstr rax, rdx, r12+LAU_NAME
    ststr rbx+APP_NAME, rax, rdx
13: ldstr rax, rdx, r12+LAU_COMMENT
    cmp qword ptr [rbx+APP_SUMMARY+8], 0
    je 14f
    test r13d, r13d
    jz 2f
    test rdx, rdx
    jz 2f
14: ststr rbx+APP_SUMMARY, rax, rdx
2:  inv icon_find, [r12+LAU_ICON], [r12+LAU_ICON+8]
    ststr rbx+APP_ICON, rax, rdx
3:  cmp qword ptr [rbx+APP_NAME+8], 0
    je 9f
    inv str_eq_nocase, [rbx+APP_SUMMARY], [rbx+APP_SUMMARY+8], [rbx+APP_NAME], [rbx+APP_NAME+8]
    jno 4f
    mov qword ptr [rbx+APP_SUMMARY+8], 0
4:  # an application only something else starts (no launcher in the menu, not a command) is not one the user knows about
    mov r12, [rbx+APP_TOKENS+VEC_AT]
    mov r13, [rbx+APP_TOKENS+VEC_LEN]
5:  cmp qword ptr [rbx+APP_ICON+8], 0
    jne 6f
    test r13, r13
    jz 6f
    inv icon_find, [r12], [r12+8]
    ststr rbx+APP_ICON, rax, rdx
    add r12, 16
    dec r13
    jmp 5b
6:  lea rdi, [rbx+APP_TOKENS]
    inv vec_push_str, , [rbx+APP_NAME], [rbx+APP_NAME+8]
    # `Cisco Packet Tracer 9.0.1` keeps its data where `Cisco Packet Tracer` does.
    mov r12, [rbx+APP_NAME]
    mov r13, [rbx+APP_NAME+8]
    mov r14, r13
61: test r13, r13
    jz 7f
    movzx eax, byte ptr [r12+r13-1]
    cmp al, '.'
    je 62f
    sub eax, '0'
    cmp eax, 10
    jae 63f
62: dec r13
    jmp 61b
63: cmp byte ptr [r12+r13-1], 32
    jne 64f
    dec r13
    jnz 63b
64: cmp r13, 3
    jbe 7f
    cmp r13, r14
    je 7f
    cmp byte ptr [r12+r13], 32
    jne 7f
    lea rdi, [rbx+APP_TOKENS]
    inv vec_push_str, , r12, r13
7:  # each once, and none that says nothing
    lea rdi, [rbx+APP_TOKENS]
    call vec_sort_strs
    lea rdi, [rbx+APP_TOKENS]
    call vec_dedup_strs
    mov rsi, [rbx+APP_TOKENS+VEC_AT]
    mov rdi, rsi
    mov rcx, [rbx+APP_TOKENS+VEC_LEN]
    mov qword ptr [rbx+APP_TOKENS+VEC_LEN], 0
71: test rcx, rcx
    jz 73f
    cmp qword ptr [rsi+8], 1
    jbe 72f
    movdqu xmm0, [rsi]
    movdqu [rdi], xmm0
    add rdi, 16
    inc qword ptr [rbx+APP_TOKENS+VEC_LEN]
72: add rsi, 16
    dec rcx
    jmp 71b
73: inv lower, [rbx+APP_NAME], [rbx+APP_NAME+8]
    ststr rbx+APP_LOWER, rax, rdx
    # the size of what was put there by hand
    cmp qword ptr [rbx+APP_SIZE], -1
    jne 8f
    cmp qword ptr [rbx+APP_SOURCE], MANUAL
    jne 8f
    mov r12, [rbx+APP_FILES+VEC_AT]
    mov r13, [rbx+APP_FILES+VEC_LEN]
    test r13, r13
    jz 8f
    xor r14d, r14d
74: inv disk_usage, [r12], [r12+8]
    add r14, rax
    add r12, 16
    dec r13
    jnz 74b
    mov [rbx+APP_SIZE], r14
8:  inv vec_push_q, r15, rbx
9:  done

# ---- the desktop's settings ----
.section .rodata
s_desktop: .asciz "XDG_CURRENT_DESKTOP"
s_backend: .asciz "GSETTINGS_BACKEND"
s_schemas: .asciz "GSETTINGS_SCHEMA_DIR"
s_profile: .asciz "DCONF_PROFILE"

# rdi, rsi: a GNOME schema → rax, rdx: its settings as gsettings lists them, a line each
fn settings, 2
    mov r12, rdi
    mov r13, rsi
    # What the user chose, what an administrator did, and what applies when neither did. Each is put in the place of the one before.
    call state_begin
    lit rdx, rcx, "dconf/user"
    inv join, [config], [config+8]
    inv state_file, rax, rdx
    lit rdi, rsi, "/etc/dconf/db"
    call state_file
    lit rdi, rsi, "/etc/dconf/profile"
    call state_file
    mov rbx, [data_dirs+VEC_AT]
    mov r14, [data_dirs+VEC_LEN]
1:  lit rdx, rcx, "glib-2.0/schemas/gschemas.compiled"
    inv join, [rbx], [rbx+8]
    inv state_file, rax, rdx
    add rbx, 16
    dec r14
    jnz 1b
    mov edi, offset s_desktop
    call 80f
    mov edi, offset s_backend
    call 80f
    mov edi, offset s_schemas
    call 80f
    mov edi, offset s_profile
    call 80f
    call sb_end
    mov r14, rax
    mov r15, rdx
    lit rdi, rsi, "settings-"
    inv concat, , , r12, r13
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    inv kept_read, rax, rdx, r14, r15
    jnz 9f
    call argv_begin
    arg_lit "gsettings"
    arg_lit "list-recursively"
    arg_str r12, r13
    call argv_end
    inv proc_run, rax, 0
    mov rbx, rax
    cmp qword ptr [rbx+PROC_STATUS], 0
    jne 8f
    inv kept_write, [rbp+v0], [rbp+v1], r14, r15, [rbx+PROC_OUT], [rbx+PROC_OUT+8]
    ldstr rax, rdx, rbx+PROC_OUT
    test rax, rax
    done
8:  no
9:  done
80: call getenv
    test rax, rax
    jz 81f
    inv sb_str, rax, rdx
81: mov dil, ';'
    jmp sb_char

# rdi, rsi: settings, rdx, rcx: key → rax, rdx: its value, without quotes; empty if it has none
fn setting, 4
    mov r12, rdx
    mov r13, rcx
    mov rdx, rsi
    mov rsi, rdi
    lea rdi, [rbp+v3]
    call cursor_init
1:  lea rdi, [rbp+v3]
    call next_line
    jno 9f
    # `org.gnome.desktop.interface icon-theme 'Zorin'`
    mov r14, rax
    mov r15, rdx
    inv find_byte, r14, r15, 32
    cmp rax, -1
    je 1b
    lea r14, [r14+rax+1]
    sub r15, rax
    dec r15
    cmp r15, r13
    jbe 1b
    cmp byte ptr [r14+r13], 32
    jne 1b
    inv str_starts, r14, r15, r12, r13
    jno 1b
    lea rdi, [r14+r13]
    mov rsi, r15
    sub rsi, r13
    call trim
    cmp rdx, 2
    jb 2f
    cmp byte ptr [rax], 39
    jne 2f
    inc rax
    sub rdx, 2
2:  test rax, rax
    done
9:  xor edx, edx
    mov eax, offset s_desktop
    test rax, rax
    done
