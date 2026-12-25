# The picture of the pointer. The display server may know the usual ones by number; if it does not, they come from the files of the
# desktop's cursor theme.
.include "macros.inc"
.include "ui.inc"
.include "wl.inc"

.section .bss
.balign 8
shapes: .skip 8                     # the display server draws them
.globl cur_theme, cur_size
cur_surface: .skip 8
cur_shape: .skip 4                  # the one that is shown, -1: not known
cur_theme: .skip 16
cur_size: .skip 8
.set K_ID, 0                        # a buffer, 0: not read yet, -1: there is none
.set K_X, 4                         # the point of it that points
.set K_Y, 8
.set K_W, 12
.set K_H, 16
.set K_SCALE, 20                    # its pixels to one of the desktop
.set K_BYTES, 32
kept_cursors: .skip C_COUNT*K_BYTES
.section .rodata
.balign 4
shape_numbers: .long 1, 4, 9, 27, 26, 29, 28
strs cursor_names, "default", "pointer", "text", "ns-resize", "ew-resize", "nwse-resize", "nesw-resize"
strs old_names, "left_ptr", "hand2", "xterm", "sb_v_double_arrow", "sb_h_double_arrow", "bd_double_arrow", "fd_double_arrow"
c_theme: .asciz "XCURSOR_THEME"
c_size: .asciz "XCURSOR_SIZE"

# There is a pointer now
fn cursor_begin
    mov dword ptr [cur_shape], -1
    cmp dword ptr [w_shapes], 0
    je 9f
    inv wl_new, "offset wl_nobody", 0
    mov [shapes], eax
    req [w_shapes], 1, eax, [pointer]
9:  done
fn cursor_end
    cmp dword ptr [shapes], 0
    je 9f
    req [shapes], 0
    mov dword ptr [shapes], 0
9:  done
# It has come to the window: the display server has forgotten what it looked like
leaf cursor_again
    mov dword ptr [cur_shape], -1
    ret

# edi: C_…
fn cursor_set
    cmp dword ptr [pointer], 0
    je 9f
    cmp edi, [cur_shape]
    je 9f
    mov [cur_shape], edi
    mov ebx, edi
    cmp dword ptr [shapes], 0
    je 1f
    req [shapes], 1, [enter_serial], [shape_numbers+rbx*4]
    done
1:  mov eax, [screen_scale]         # sharp on every screen: at least as many pixels as it needs
    add eax, 119
    xor edx, edx
    mov ecx, 120
    div ecx
    mov r13d, eax
    shl ebx, 5
    lea r12, [kept_cursors+rbx]
    shr ebx, 5
    cmp dword ptr [r12+K_ID], 0
    je 2f
    cmp [r12+K_SCALE], r13d
    je 3f
2:  mov [r12+K_SCALE], r13d
    inv read_cursor, rbx, r12
3:  mov eax, [r12+K_ID]
    cmp eax, -1
    je 9f
    cmp dword ptr [cur_surface], 0
    jne 4f
    inv wl_new, "offset wl_nobody", 0
    mov [cur_surface], eax
    req [w_compositor], 0, eax
4:  req [cur_surface], 1, [r12+K_ID], 0, 0
    req [cur_surface], 2, 0, 0, 0x7fffffff, 0x7fffffff
    cmp qword ptr [comp_version], 3
    jb 5f
    req [cur_surface], 8, [r12+K_SCALE]
5:  req [cur_surface], 6
    req [pointer], 0, [enter_serial], [cur_surface], [r12+K_X], [r12+K_Y]
9:  done

# Reads one from the theme. edi: C_…, rsi: K_…
fn read_cursor, 4
    mov ebx, edi
    shl ebx, 4
    mov r12, rsi
    mov dword ptr [r12+K_ID], -1
    cmp qword ptr [cur_size], 0
    jne 1f
    call cursor_theme
1:  lit r8, r9, "Adwaita"
    mov [rbp+v0], r8
    mov [rbp+v1], r9
    inv cursor_file, [cur_theme], [cur_theme+8], [cursor_names+rbx], [cursor_names+rbx+8]
    jnz 2f
    inv cursor_file, [cur_theme], [cur_theme+8], [old_names+rbx], [old_names+rbx+8]
    jnz 2f
    inv cursor_file, [rbp+v0], [rbp+v1], [cursor_names+rbx], [cursor_names+rbx+8]
    jnz 2f
    inv cursor_file, [rbp+v0], [rbp+v1], [old_names+rbx], [old_names+rbx+8]
    jz 9f
2:  mov ecx, [cur_size]
    imul ecx, [r12+K_SCALE]
    inv cursor_best, rax, rdx, rcx
    jz 9f
    mov rbx, rax
    mov eax, [rbx+16]
    mov ecx, [rbx+20]
    mov [r12+K_W], eax
    mov [r12+K_H], ecx
    imul eax, ecx
    lea r13d, [rax*4]
    # the point, in pixels of the desktop
    mov eax, [rbx+24]
    xor edx, edx
    div dword ptr [r12+K_SCALE]
    mov [r12+K_X], eax
    mov eax, [rbx+28]
    xor edx, edx
    div dword ptr [r12+K_SCALE]
    mov [r12+K_Y], eax
    # a buffer takes whole numbers of the scale only
    mov eax, [r12+K_W]
    xor edx, edx
    div dword ptr [r12+K_SCALE]
    test edx, edx
    jnz 6f
    mov eax, [r12+K_H]
    xor edx, edx
    div dword ptr [r12+K_SCALE]
    test edx, edx
    jz 7f
6:  mov dword ptr [r12+K_SCALE], 1
7:  mov edi, offset cursor_mem
    mov esi, 1
    sys 319
    mov r14, rax
    lea rsi, [rbx+36]
    inv sys_write, r14, , r13
    inv wl_new, "offset wl_nobody", 0
    mov r15d, eax
    req [w_shm], 0, eax, r13d
    inv wl_flush, r14
    inv sys_close, r14
    inv wl_new, "offset wl_nobody", 0
    mov [r12+K_ID], eax
    mov ecx, [r12+K_W]
    shl ecx, 2
    req r15d, 0, eax, 0, [r12+K_W], [r12+K_H], ecx, 0
    req r15d, 1
9:  done
# rdi, rsi: a cursor file, edx: a size in pixels → rax: the head of the picture that comes closest: its width is at 16, its height at 20, the
# point that points at 24 and 28, its pixels are at 36
fn cursor_best, 1
    mov r13, rdi
    mov r14, rsi
    mov edi, edx
    mov ecx, [r13+12]               # how many
    mov eax, [r13+4]                # the first entry of the table
    lea rsi, [r13+rax]
    mov r8d, 0x7fffffff             # the best so far
    xor r15d, r15d
3:  test ecx, ecx
    jz 5f
    dec ecx
    lea rax, [rsi+12]
    sub rax, r13
    cmp rax, r14
    ja 5f
    cmp dword ptr [rsi], 0xfffd0002 # a picture
    jne 4f
    mov eax, [rsi+4]
    sub eax, edi
    mov edx, eax
    neg edx
    cmovns eax, edx
    cmp eax, r8d
    jae 4f
    mov r8d, eax
    mov r15d, [rsi+8]
4:  add rsi, 12
    jmp 3b
5:  test r15d, r15d
    jz 9f
    lea rax, [r15+36]
    cmp rax, r14
    ja 9f
    lea rbx, [r13+r15]
    mov eax, [rbx+16]
    mov ecx, [rbx+20]
    cmp eax, 512
    ja 9f
    cmp ecx, 512
    ja 9f
    imul eax, ecx
    test eax, eax
    jz 9f
    lea eax, [rax*4]
    lea rax, [r15+rax+36]
    cmp rax, r14
    ja 9f
    mov rax, rbx
    test rax, rax
    done
9:  no

.section .rodata
cursor_mem: .asciz "app-manager-cursor"

# Which theme, and how large
fn cursor_theme, 2
    lit rdi, rsi, "org.gnome.desktop.interface"
    call settings
    mov r12, rax
    mov r13, rdx
    mov edi, offset c_theme
    call getenv
    test rdx, rdx
    jnz 1f
    lit rdx, rcx, "cursor-theme"
    inv setting, r12, r13
    test rdx, rdx
    jnz 1f
    lit rax, rdx, "default"
1:  inv dup, rax, rdx
    ststr cur_theme, rax, rdx
    mov edi, offset c_size
    call getenv
    test rdx, rdx
    jnz 2f
    lit rdx, rcx, "cursor-size"
    inv setting, r12, r13
2:  inv parse_num, rax, rdx
    jno 3f
    cmp rax, 8
    jb 3f
    cmp rax, 256
    jbe 4f
3:  mov eax, 24
4:  mov [cur_size], rax
    done

# rdi, rsi: theme, rdx, rcx: name → rax, rdx: the file, or 0. Themes stand on others.
.set DEEPEST, 6
fn cursor_file, 6
    mov [rbp+v0], rdi
    mov [rbp+v1], rsi
    mov r12, rdx
    mov r13, rcx
    mov qword ptr [rbp+v2], DEEPEST
1:  xor ebx, ebx
2:  call icon_folder
    jz 5f
    inv join, rax, rdx, [rbp+v0], [rbp+v1]
    mov r14, rax
    mov r15, rdx
    lit r8, r9, "cursors"
    inv join, r14, r15, r8, r9
    inv join, rax, rdx, r12, r13
    inv read_file, rax, rdx
    test rax, rax
    jz 4f
    cmp rdx, 16
    jb 4f
    cmp dword ptr [rax], 0x72756358 # Xcur
    jne 4f
    test rax, rax
    done
4:  inc ebx
    jmp 2b
5:  # what it stands on
    dec qword ptr [rbp+v2]
    jz 9f
    xor ebx, ebx
6:  call icon_folder
    jz 9f
    inc ebx
    inv join, rax, rdx, [rbp+v0], [rbp+v1]
    lit r8, r9, "index.theme"
    inv join, rax, rdx, r8, r9
    inv read_file, rax, rdx
    test rax, rax
    jz 6b
    mov r14, rax
    mov r15, rdx
    lit rdx, rcx, "Inherits="
    inv str_find, r14, r15
    cmp rax, -1
    je 6b
    lea rcx, [r14+rax+9]
    add r15, r14
    mov [rbp+v0], rcx
7:  cmp rcx, r15
    jae 8f
    cmp byte ptr [rcx], ','
    je 8f
    cmp byte ptr [rcx], 32
    jbe 8f
    inc rcx
    jmp 7b
8:  sub rcx, [rbp+v0]
    mov [rbp+v1], rcx
    jnz 1b
9:  no
# ebx: which → rax, rdx: a folder icon themes are in; no after the last
fn icon_folder
    cmp ebx, 0
    jne 1f
    lit rdx, rcx, ".icons"
    inv join, [home], [home+8]
    test rax, rax
    done
1:  cmp ebx, 1
    jne 2f
    lit rdx, rcx, ".local/share/icons"
    inv join, [home], [home+8]
    test rax, rax
    done
2:  cmp ebx, 2
    jne 3f
    lit rax, rdx, "/usr/share/icons"
    test rax, rax
    done
3:  no
