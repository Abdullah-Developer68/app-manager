# Finds an application's icon file the way the desktop does: the user's theme first, then what it inherits, then `hicolor`.
.include "macros.inc"

.section .bss
.balign 8
folders: .skip VEC_SIZE             # folders to look in, best first
bases: .skip VEC_SIZE
known: .skip 8                      # what was found in them before, by name: a string's place, or an empty string's
icon_state: .skip 16
news: .skip 8                       # something was looked for that was not known

# The size, in pixels, icons are picked for: the largest place they are shown at, on a 2x display.
.set WANTED, 96
.set SCALABLE, -1
.set NO_SIZE, -2

# The kinds of folder launchers take their icons from.
strs icon_kinds, "apps", "categories", "devices", "preferences", "legacy"

# rdi, rsi: name of the desktop's icon theme
fn icons_new, 12
    .set i_queue, v0
    .set i_seen, v1
    .set i_sized, v2
    .set i_next, v3
    .set i_base, v4
    .set i_left, v5
    .set i_cur, v8
    mov r12, rdi
    mov r13, rsi
    mov edi, 16
    call vec_new
    mov [rbp+i_queue], rax
    inv vec_push_str, rax, r12, r13
    mov edi, 16
    call vec_new
    mov [rbp+i_seen], rax
    mov qword ptr [rbp+i_next], 0
    inv vec_init, "offset folders", 16
    inv vec_init, "offset bases", 16
    lit rdx, rcx, ".icons"
    inv join, [home], [home+8]
    call 90f
    mov rbx, [data_dirs+VEC_AT]
    mov r12, [data_dirs+VEC_LEN]
1:  lit rdx, rcx, "icons"
    inv join, [rbx], [rbx+8]
    call 90f
    add rbx, 16
    dec r12
    jnz 1b
2:  # the next theme
    mov rcx, [rbp+i_queue]
    mov rax, [rbp+i_next]
    cmp rax, [rcx+VEC_LEN]
    jae 7f
    inc qword ptr [rbp+i_next]
    shl rax, 4
    add rax, [rcx+VEC_AT]
    mov r12, [rax]
    mov r13, [rax+8]
    test r13, r13
    jz 2b
    inv find_byte, r12, r13, '/'
    cmp rax, -1
    jne 2b
    inv vec_add_new, [rbp+i_seen], r12, r13
    jno 2b
    mov edi, 24
    call vec_new
    mov [rbp+i_sized], rax
    mov rax, [bases+VEC_AT]
    mov [rbp+i_base], rax
    mov rax, [bases+VEC_LEN]
    mov [rbp+i_left], rax
3:  cmp qword ptr [rbp+i_left], 0
    je 5f
    mov rax, [rbp+i_base]
    inv join, [rax], [rax+8], r12, r13
    mov r14, rax
    mov r15, rdx
    inv is_dir, r14, r15
    jno 4f
    if_is r12, r13, "hicolor", 31f
    inv add_inherited, r14, r15, [rbp+i_queue]
31: inv application_folders, r14, r15, [rbp+i_sized]
4:  add qword ptr [rbp+i_base], 16
    dec qword ptr [rbp+i_left]
    jmp 3b
5:  # (stable: of two folders with one size, the one from the more important place stays first)
    mov rax, [rbp+i_sized]
    inv sort, [rax+VEC_AT], [rax+VEC_LEN], 24, "offset cmp_first"
    mov rax, [rbp+i_sized]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
6:  test r12, r12
    jz 61f
    inv vec_push_str, "offset folders", [rbx+8], [rbx+16]
    add rbx, 24
    dec r12
    jmp 6b
61: mov rcx, [rbp+i_queue]
    mov rax, [rbp+i_next]
    cmp rax, [rcx+VEC_LEN]
    jb 2b
    lit r12, r13, "Adwaita"
    inv vec_has_str, [rbp+i_seen], r12, r13
    jno 62f
    lit r12, r13, "hicolor"
    inv vec_has_str, [rbp+i_seen], r12, r13
    jyes 7f
62: inv vec_push_str, [rbp+i_queue], r12, r13
    jmp 2b
7:  mov rbx, [data_dirs+VEC_AT]
    mov r12, [data_dirs+VEC_LEN]
71: lit rdx, rcx, "pixmaps"
    inv join, [rbx], [rbx+8]
    mov r14, rax
    mov r15, rdx
    inv is_dir, r14, r15
    jno 72f
    inv vec_push_str, "offset folders", r14, r15
72: add rbx, 16
    dec r12
    jnz 71b

    # what was found in these folders before
    call state_begin
    mov rbx, [folders+VEC_AT]
    mov r12, [folders+VEC_LEN]
8:  test r12, r12
    jz 81f
    inv state_file, [rbx], [rbx+8]
    inv sb_str, [rbx], [rbx+8]
    mov dil, 32
    call sb_char
    add rbx, 16
    dec r12
    jmp 8b
81: call sb_end
    ststr icon_state, rax, rdx
    mov edi, 400
    call map_new
    mov [known], rax
    mov qword ptr [news], 0
    lit rdi, rsi, "icon-places"
    inv kept_read, , , [icon_state], [icon_state+8]
    jz 89f
    lea rdi, [rbp+i_cur]
    inv cursor_init, , rax
82: lea rdi, [rbp+i_cur]
    call next_line
    jno 89f
    mov r12, rax
    mov r13, rdx
    inv find_byte, r12, r13, 9
    cmp rax, -1
    je 82b
    mov r14, rax
    lea rdi, [r12+rax+1]
    mov rsi, r13
    sub rsi, rax
    dec rsi
    call dup
    mov rbx, rax
    mov r15, rdx
    inv note_icon, r12, r14, rbx, r15
    jmp 82b
89: done
90: # adds a folder that is there
    push rax
    push rdx
    inv is_dir, rax, rdx
    pop rdx
    pop rsi
    jno 91f
    inv vec_push_str, "offset bases"
91: ret
leaf cmp_first
    mov rax, [rdi]
    cmp rax, [rsi]
    seta al
    setb cl
    movzx eax, al
    movzx ecx, cl
    sub eax, ecx
    ret

# rdi, rsi: name, rdx, rcx: the icon's path, or an empty string
fn note_icon
    mov r12, rdx
    mov r13, rcx
    mov rdx, rsi
    mov rsi, rdi
    inv map_put, [known]
    mov rbx, rax
    mov edi, 16
    call alloc
    mov [rbx], rax
    ststr rax, r12, r13
    done

# rdi, rsi: folder of a theme, rdx: list: adds the themes it builds on
fn add_inherited, 8
    mov rbx, rdx
    lit rdx, rcx, "index.theme"
    call join
    inv read_file, rax, rdx
    test rax, rax
    jz 9f
    lea rdi, [rbp+v3]
    inv cursor_init, , rax
1:  lea rdi, [rbp+v3]
    call next_line
    jno 9f
    mov r12, rax
    mov r13, rdx
    if_starts r12, r13, "Inherits=", 2f
    jmp 1b
2:  lea rdi, [rbp+v7]
    lea rsi, [r12+9]
    lea rdx, [r13-9]
    call cursor_init
3:  lea rdi, [rbp+v7]
    mov dl, ','
    call next_part
    jno 9f
    inv trim, rax, rdx
    inv vec_push_str, rbx, rax
    jmp 3b
9:  done

# rdi, rsi: folder → rax: list of the folders in it, links to folders included
fn subdirs
    mov r12, rdi
    mov r13, rsi
    mov edi, 16
    call vec_new
    mov r14, rax
    inv read_dir, r12, r13
    mov rbx, [rax+VEC_AT]
    mov r15, [rax+VEC_LEN]
1:  test r15, r15
    jz 9f
    cmp qword ptr [rbx+DIR_KIND], 8
    je 3f
    inv join, r12, r13, [rbx], [rbx+8]
    cmp qword ptr [rbx+DIR_KIND], 4
    je 2f
    push rax
    push rdx
    inv is_dir, rax, rdx
    pop rdx
    pop rax
    jno 3f
2:  inv vec_push_str, r14, rax
3:  add rbx, DIR_BYTES
    dec r15
    jmp 1b
9:  mov rax, r14
    done

# rdi, rsi: name of a folder (`48x48@2x`, `scalable`, `32`) → rax: the size of the icons in it, SCALABLE or NO_SIZE
fn folder_size
    mov r12, rdi
    mov r13, rsi
    mov ebx, 1
    mov r14, r13                    # length of what is before `@`
    inv find_byte, r12, r13, '@'
    cmp rax, -1
    je 1f
    mov r14, rax
    lea rdi, [r12+rax+1]
    mov rsi, r13
    sub rsi, rax
    dec rsi
11: test rsi, rsi
    jz 12f
    cmp byte ptr [rdi+rsi-1], 'x'
    jne 12f
    dec rsi
    jmp 11b
12: call parse_num
    mov ecx, 1
    cmovnz rbx, rax
    cmovz rbx, rcx
1:  inv find_byte, r12, r14, 'x'
    cmp rax, -1
    cmovne r14, rax
    inv parse_num, r12, r14
    jno 2f
    imul rax, rbx
    done
2:  if_starts r12, r13, "scalable", 3f
    mov rax, NO_SIZE
    done
3:  mov rax, SCALABLE
    done

# rdi: list, rsi: size, rdx, rcx: folder
fn add_sized
    mov rbx, rsi
    mov r12, rdx
    mov r13, rcx
    call vec_push
    ststr rax+8, r12, r13
    xor ecx, ecx
    cmp rbx, SCALABLE
    je 1f
    mov rcx, rbx
    sub rcx, WANTED-1
    cmp rbx, WANTED
    jae 1f
    mov ecx, WANTED                 # enlarging looks worse than shrinking
    sub rcx, rbx
    imul rcx, rcx, 100
1:  mov [rax], rcx
    done

# rdi, rsi: a theme, rdx: list. Adds its `48x48/apps`, `scalable/apps` or `apps/48` folders, and the same for the other kinds.
fn application_folders, 6
    mov [rbp+v0], rdx
    call subdirs
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
1:  test r12, r12
    jz 9f
    inv path_name, [rbx], [rbx+8]
    mov r13, rax
    mov r14, rdx
    inv in_table, r13, r14, "offset icon_kinds"
    jyes 5f
    inv folder_size, r13, r14
    cmp rax, NO_SIZE
    je 8f
    mov r13, rax
    mov r14d, offset icon_kinds
2:  cmp qword ptr [r14], 0
    je 8f
    inv join, [rbx], [rbx+8], [r14], [r14+8]
    mov r15, rax
    mov [rbp+v1], rdx
    inv is_dir, rax, rdx
    jno 3f
    inv add_sized, [rbp+v0], r13, r15, [rbp+v1]
3:  add r14, 16
    jmp 2b
5:  inv subdirs, [rbx], [rbx+8]
    mov r13, [rax+VEC_AT]
    mov r14, [rax+VEC_LEN]
6:  test r14, r14
    jz 8f
    inv path_name, [r13], [r13+8]
    inv folder_size, rax, rdx
    cmp rax, NO_SIZE
    je 7f
    inv add_sized, [rbp+v0], rax, [r13], [r13+8]
7:  add r13, 16
    dec r14
    jmp 6b
8:  add rbx, 16
    dec r12
    jmp 1b
9:  done

# rdi, rsi: what a launcher says its icon is → rax, rdx: the file, or 0
fn icon_find, 2
    mov r12, rdi
    mov r13, rsi
    test r13, r13
    jz 9f
    cmp byte ptr [r12], '/'
    jne 1f
    inv is_file, r12, r13
    jno 9f
    inv drawable, r12, r13
    jno 9f
    mov rax, r12
    mov rdx, r13
    test rax, rax
    done
1:  if_ends r12, r13, ".png", 2f
    if_ends r12, r13, ".svg", 2f
    if_ends r12, r13, ".xpm", 2f
    jmp 3f
2:  sub r13, 4
3:  inv find_byte, r12, r13, '/'
    cmp rax, -1
    jne 9f
    inv map_get, [known], r12, r13
    jz 4f
    mov rbx, [rax]
    cmp qword ptr [rbx+8], 0
    je 9f
    # (one that is a link to somewhere else may have gone without its folder changing)
    inv is_file, [rbx], [rbx+8]
    jno 4f
    mov rax, [rbx]
    mov rdx, [rbx+8]
    test rax, rax
    done
4:  mov qword ptr [news], 1
    mov rbx, [folders+VEC_AT]
    mov r14, [folders+VEC_LEN]
5:  test r14, r14
    jz 8f
    xor r15d, r15d
6:  call sb_begin
    inv sb_str, [rbx], [rbx+8]
    mov dil, '/'
    call sb_char
    inv sb_str, r12, r13
    test r15d, r15d
    jnz 61f
    say_ ".svg"
    jmp 62f
61: say_ ".png"
62: call sb_peek
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    inv is_file, rax, rdx
    jyes 7f
    inc r15d
    cmp r15d, 2
    jb 6b
    add rbx, 16
    dec r14
    jmp 5b
7:  inv dup, [rbp+v0], [rbp+v1]
    mov [rbp+v0], rax
    inv dup, r12, r13
    inv note_icon, rax, r13, [rbp+v0], [rbp+v1]
    mov rax, [rbp+v0]
    mov rdx, [rbp+v1]
    test rax, rax
    done
8:  inv dup, r12, r13
    inv note_icon, rax, r13, r12, 0
9:  no

# rdi, rsi: file → yes if we can draw it. One with no extension is looked into.
strs image_kinds, "png", "svg", "jpg", "jpeg", "webp"
fn drawable, 2
    mov r12, rdi
    mov r13, rsi
    call path_ext
    test rdx, rdx
    jz 1f
    inv lower, rax, rdx
    inv in_table, rax, rdx, "offset image_kinds"
    done
1:  lea rdx, [rbp+v1]
    inv read_head, r12, r13, , 8
    cmp rax, 5
    jl 8f
    mov eax, [rbp+v1]
    cmp eax, 0x474e5089             # \x89PNG
    je 9f
    cmp eax, 0x6d783f3c             # <?xm
    je 9f
    cmp eax, 0x6776733c             # <svg
    je 9f
8:  no
9:  yes

# Remembers for the next time what was found.
fn icons_keep
    cmp qword ptr [news], 0
    je 9f
    mov qword ptr [news], 0
    call sb_begin
    inv map_each, [known], "offset write_place"
    call sb_end
    mov r8, rax
    mov r9, rdx
    lit rdi, rsi, "icon-places"
    inv kept_write, , , [icon_state], [icon_state+8]
9:  done
fn write_place
    mov rbx, rdi
    inv sb_str, [rbx], [rbx+8]
    mov dil, 9
    call sb_char
    mov rax, [rbx+24]
    inv sb_str, [rax], [rax+8]
    mov dil, 10
    call sb_char
    done
