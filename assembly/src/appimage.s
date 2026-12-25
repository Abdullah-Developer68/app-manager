# AppImages: single-file programs that can lie anywhere, so the usual folders are searched for them.
.include "macros.inc"

strs image_folders, "Applications", "AppImages", "Apps", "Downloads", "Desktop", "bin", ".local/bin", ".appimages", ".local/share/appimages"
strs no_names, "x86", "x64", "amd64", "arm64", "aarch64", "linux", "latest", "64"

# → rax: list of the AppImages in the usual folders, each once, with links followed
fn appimages_find
    mov edi, 16
    call vec_new
    mov rbx, rax
    mov r12d, offset image_folders
1:  cmp qword ptr [r12], 0
    je 2f
    inv join, [home], [home+8], [r12], [r12+8]
    inv search_images, rax, rdx, 0, rbx
    add r12, 16
    jmp 1b
2:  lit rdi, rsi, "/opt"
    inv search_images, , , 0, rbx
    inv vec_sort_strs, rbx
    inv vec_dedup_strs, rbx
    mov rax, rbx
    done

# rdi, rsi: folder, rdx: how deep it is, rcx: list
fn search_images, 4
    mov r12, rdi
    mov r13, rsi
    mov [rbp+v0], rdx
    mov [rbp+v1], rcx
    call read_dir
    mov rbx, [rax+VEC_AT]
    mov r15, [rax+VEC_LEN]
1:  test r15, r15
    jz 9f
    inv image_name, [rbx], [rbx+8]
    jno 3f
    inv join, r12, r13, [rbx], [rbx+8]
    mov [rbp+v2], rax
    mov [rbp+v3], rdx
    inv is_appimage, rax, rdx
    jno 3f
    inv realpath, [rbp+v2], [rbp+v3]
    test rax, rax
    jz 4f
    mov rsi, rax
    inv vec_push_str, [rbp+v1]
    jmp 4f
3:  cmp qword ptr [rbp+v0], 1
    jae 4f
    inv entry_is_dir, r12, r13, rbx
    jno 4f
    inv join, r12, r13, [rbx], [rbx+8]
    inv search_images, rax, rdx, 1, [rbp+v1]
4:  add rbx, DIR_BYTES
    dec r15
    jmp 1b
9:  done

# rdi, rsi: path → yes if it is named like one
fn image_name
    call path_ext
    mov rdi, rax
    mov rsi, rdx
    lit rdx, rcx, "appimage"
    call str_eq_nocase
    done

# rdi, rsi: path → yes for a program carrying the AppImage mark (`AI` at byte 8). A half-finished download or a text file has none.
fn is_appimage, 2
    lea rdx, [rbp+v1]
    inv read_head, , , , 10
    cmp rax, 10
    jne 8f
    cmp dword ptr [rbp+v1], 0x464c457f
    jne 8f
    cmp word ptr [rbp+v1+8], 0x4941
    jne 8f
    yes
8:  no

# rdi, rsi: `Elyx-1.2.3-x86_64.AppImage` → rax, rdx: `Elyx`
fn image_title, 4
    call path_stem
    mov r12, rax
    mov r13, rdx
    lea r14, [rax+rdx]
    call sb_begin
    mov rbx, r12
1:  cmp rbx, r14
    jae 5f
    mov r15, rbx
2:  cmp r15, r14
    jae 3f
    movzx eax, byte ptr [r15]
    cmp al, '-'
    je 3f
    cmp al, '_'
    je 3f
    cmp al, 32
    je 3f
    inc r15
    jmp 2b
3:  mov rsi, r15
    sub rsi, rbx
    jz 4f
    inv lower, rbx
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    # a version ends the name
31: test rdx, rdx
    jz 32f
    cmp byte ptr [rax], 'v'
    jne 33f
    inc rax
    dec rdx
    jmp 31b
33: movzx eax, byte ptr [rax]
    sub eax, '0'
    cmp eax, 10
    jb 5f
32: inv in_table, [rbp+v0], [rbp+v1], "offset no_names"
    jyes 5f
    call sb_len
    test rax, rax
    jz 34f
    mov dil, 32
    call sb_char
34: mov rsi, r15
    sub rsi, rbx
    inv sb_str, rbx
4:  lea rbx, [r15+1]
    jmp 1b
5:  call sb_len
    test rax, rax
    jnz 6f
    inv sb_str, r12, r13
6:  call sb_end
    # its first letter as a capital
    test rdx, rdx
    jz 9f
    movzx ecx, byte ptr [rax]
    sub ecx, 'a'
    cmp ecx, 26
    jae 9f
    sub byte ptr [rax], 32
9:  done
