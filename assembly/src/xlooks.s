# What GNOME tells programs of X about fonts, theme and pointer. The session's own display for X has a service for this; here we do it.
.include "macros.inc"
.include "layer.inc"

.section .bss
.balign 8
.globl fonts_ready
fonts_ready: .skip 8                # titles can be written
known: .skip 8                      # map of all names a launcher here is for: files, and what they say their windows are called
known_as: .skip 16                  # the launcher the program was started with: for windows of any other name
look: .skip 16                      # the desktop's settings
layout: .skip 16                    # and those of title bars
set_count: .skip 8
settings_window: .skip 8
text_scale: .skip 8                 # in 1000ths
hand_size: .skip 8                  # of the pointer, in pixels
lower: .skip TEXTS+1
.section .rodata
launched_by: .asciz "GIO_LAUNCHED_DESKTOP_FILE"

# Everything that can be read while Xwayland starts
fn looks_begin
    call theme_read
    lit rdi, rsi, "org.gnome.desktop.interface"
    call settings
    ststr look, rax, rdx
    lit rdi, rsi, "org.gnome.desktop.wm.preferences"
    call settings
    lit r8, r9, "button-layout"
    inv setting, rax, rdx, r8, r9
    ststr layout, rax, rdx
    # (some choose a dark theme without saying that they like it dark)
    lit rdx, rcx, "gtk-theme"
    call look_at
    mov rbx, rax
    mov r12, rdx
    if_ends rbx, r12, "-dark", 1f
    if_ends rbx, r12, "-Dark", 1f
    jmp 2f
1:  mov dword ptr [desk_dark], 1
2:  mov qword ptr [fonts_bold], 1
    inv fonts_load, [desk_font], [desk_font+8]
    setnz al
    movzx eax, al
    mov [fonts_ready], rax
    call known_read
    # Settings > Accessibility > Large Text
    mov qword ptr [text_scale], 1000
    lit rdx, rcx, "text-scaling-factor"
    call look_at
    inv parse_decimal, rax, rdx
    jno 3f
    mov eax, 1000
    cvtsi2sd xmm1, eax
    mulsd xmm0, xmm1
    cvtsd2si rax, xmm0
    cmp rax, 500
    jb 3f
    cmp rax, 3000
    ja 3f
    mov [text_scale], rax
3:  # The pointer stays as large as everywhere else. (Its size is in pixels, and here one pixel is one of the screen's.)
    lit rdx, rcx, "cursor-size"
    call look_at
    inv parse_num, rax, rdx
    jno 4f
    test rax, rax
    jnz 5f
4:  mov eax, 24
5:  mov rcx, [screen_given]
    test rcx, rcx
    cmovz rcx, [l_scale]
    imul rax, rcx
    add rax, 500
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov [hand_size], rax
    done
# rdx, rcx: a setting → rax, rdx: what it is
leaf look_at
    mov rdi, [look]
    mov rsi, [look+8]
    jmp setting

# ---- by which name the desktop knows the program of a window, and so its icon and its place in the dock ----
fn known_read, 4
    mov edi, offset launched_by
    call getenv
    test rdx, rdx
    jz 9f
    inv path_stem, rax, rdx
    ststr known_as, rax, rdx
    test rdx, rdx
    jz 9f
    mov edi, 512
    call map_new
    mov [known], rax
    lea rdi, [rbp+v3]
    inv vec_init, , 16
    mov rbx, [data_dirs+VEC_AT]
    mov r12, [data_dirs+VEC_LEN]
1:  test r12, r12
    jz 2f
    lit rdx, rcx, "applications"
    inv join, [rbx], [rbx+8]
    lea r8, [rbp+v3]
    inv launcher_files, rax, rdx, r8
    add rbx, 16
    dec r12
    jmp 1b
2:  mov rbx, [rbp+v3+VEC_AT]
    mov r12, [rbp+v3+VEC_LEN]
3:  test r12, r12
    jz 9f
    inv path_stem, [rbx], [rbx+8]
    inv known_add, rax, rdx
    inv read_file, [rbx], [rbx+8]
    test rax, rax
    jz 5f
    mov r13, rax
    mov r14, rdx
    lit rdx, rcx, "\nStartupWMClass="
    inv str_find, r13, r14
    cmp rax, -1
    je 5f
    lea r15, [r13+rax+16]
    add r14, r13
    mov rsi, r15
4:  cmp rsi, r14
    jae 41f
    cmp byte ptr [rsi], 10
    je 41f
    inc rsi
    jmp 4b
41: sub rsi, r15
    inv trim, r15
    test rdx, rdx
    jz 5f
    inv known_add, rax, rdx
5:  add rbx, 16
    dec r12
    jmp 3b
9:  done
leaf known_add
    mov rdx, rsi
    mov rsi, rdi
    mov rdi, [known]
    jmp map_put
# rdi, rsi: class of a window, empty if it has none → rax, rdx: the name for the desktop
fn app_named
    mov r12, rdi
    mov r13, rsi
    cmp qword ptr [known], 0
    je 8f
    test r13, r13
    jz 7f
    inv map_get, [known], r12, r13
    jyes 8f
    # (the other way GNOME looks for it)
    cmp r13, TEXTS
    ja 7f
    xor ecx, ecx
1:  mov al, [r12+rcx]
    cmp al, 32
    jne 2f
    mov al, '-'
2:  cmp al, 'A'
    jb 3f
    cmp al, 'Z'
    ja 3f
    or al, 32
3:  mov [lower+rcx], al
    inc ecx
    cmp rcx, r13
    jb 1b
    inv map_get, [known], "offset lower", r13
    jyes 8f
7:  ldstr rax, rdx, known_as
    done
8:  mov rax, r12
    mov rdx, r13
    done

# ---- telling the programs ----
.macro set_text name, value
    lit rdx, rcx, "\value"
    call look_at
    mov rcx, rdx
    mov rdx, rax
    lit rdi, rsi, "\name"
    call text_add
.endm
.macro set_flag name, value
    lit rdx, rcx, "\value"
    call look_at
    ststr flag_text, rax, rdx
    lit rdi, rsi, "\name"
    call flag_add
.endm
.macro set_number name, value
    lit rdi, rsi, "\name"
    mov edx, \value
    call number_add
.endm
fn looks_end, 6
    # how large programs shall draw
    mov rax, [l_scale]
    imul rax, [text_scale]
    add rax, 500
    xor edx, edx
    mov ecx, 1000
    div rcx
    cmp rax, 1000
    jae 1f
    mov eax, 1000
1:  mov r12, rax                    # in 1000ths
    imul rax, rax, 96*1024
    add rax, 500
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov r13d, eax                   # dots per inch, as this protocol counts them
    mov rax, r12
    xor edx, edx
    div rcx
    mov r14d, eax                   # by which whole number they enlarge everything
    # smooth letters: whether, how, and in which order a pixel has its colours
    lit rdx, rcx, "font-antialiasing"
    call look_at
    test rdx, rdx
    jnz 2f
    lit rax, rdx, "grayscale"
2:  mov rbx, rax
    mov r15, rdx
    mov dword ptr [rbp+v0], 1
    if_is rbx, r15, "none", 3f
    jmp 4f
3:  mov dword ptr [rbp+v0], 0
4:  lit r8, r9, "none"
    ststr rbp+v2, r8, r9
    if_is rbx, r15, "rgba", 5f
    jmp 6f
5:  lit rdx, rcx, "font-rgba-order"
    call look_at
    test rdx, rdx
    jnz 51f
    lit rax, rdx, "rgb"
51: ststr rbp+v2, rax, rdx
6:  mov dword ptr [rbp+v0+4], 1
    lit rdx, rcx, "font-hinting"
    call look_at
    test rdx, rdx
    jnz 61f
    lit rax, rdx, "slight"
61: mov rbx, rax
    mov r15, rdx
    if_is rbx, r15, "none", 62f
    jmp 63f
62: mov dword ptr [rbp+v0+4], 0
63: lit rdi, rsi, "hint"
    inv concat, , , rbx, r15
    ststr rbp+v4, rax, rdx

    # XSETTINGS: byte order, serial number, how many, and then each
    mov qword ptr [set_count], 0
    call sb_begin
    .irp each, 0, 1, 0
    mov edi, \each
    call sb_long
    .endr
    set_number "Xft/DPI", r13d
    mov eax, r13d
    xor edx, edx
    div r14d
    mov ebx, eax
    set_number "Gdk/UnscaledDPI", ebx
    set_number "Gdk/WindowScalingFactor", r14d
    set_text "Net/ThemeName", "gtk-theme"
    set_text "Net/IconThemeName", "icon-theme"
    set_text "Gtk/FontName", "font-name"
    set_text "Gtk/MonospaceFontName", "monospace-font-name"
    set_text "Gtk/CursorThemeName", "cursor-theme"
    lit rdi, rsi, "Gtk/DecorationLayout"
    inv text_add, , , [layout], [layout+8]
    set_flag "Gtk/EnableAnimations", "enable-animations"
    set_flag "Net/CursorBlink", "cursor-blink"
    set_flag "Gtk/OverlayScrolling", "overlay-scrolling"
    set_number "Xft/Antialias", [rbp+v0]
    set_number "Xft/Hinting", [rbp+v0+4]
    lit rdi, rsi, "Xft/HintStyle"
    inv text_add, , , [rbp+v4], [rbp+v4+8]
    lit rdi, rsi, "Xft/RGBA"
    inv text_add, , , [rbp+v2], [rbp+v2+8]
    set_number "Gtk/CursorThemeSize", [hand_size]
    call sb_peek
    mov rbx, rax
    mov r15, rdx
    mov ecx, [set_count]
    mov [rbx+8], ecx
    call window_blank
    mov [settings_window], eax
    inv x_set_prop, [settings_window], [atoms+A_XSETTINGS_SETTINGS], [atoms+A_XSETTINGS_SETTINGS], 8, rbx, r15
    call settings_own

    # the same for older programs
    call sb_begin
    say_ "Xft.dpi:\t"
    lea edi, [r13+512]
    shr edi, 10
    call sb_num
    say_ "\nXft.antialias:\t"
    mov edi, [rbp+v0]
    call sb_num
    say_ "\nXft.hinting:\t"
    mov edi, [rbp+v0+4]
    call sb_num
    say_ "\nXft.hintstyle:\t"
    inv sb_str, [rbp+v4], [rbp+v4+8]
    say_ "\nXft.rgba:\t"
    inv sb_str, [rbp+v2], [rbp+v2+8]
    say_ "\nXcursor.size:\t"
    mov rdi, [hand_size]
    call sb_num
    lit rdx, rcx, "cursor-theme"
    call look_at
    test rdx, rdx
    jz 7f
    mov rbx, rax
    mov r15, rdx
    say_ "\nXcursor.theme:\t"
    inv sb_str, rbx, r15
7:  mov dil, 10
    call sb_char
    call sb_peek
    mov r8, rax
    mov r9, rdx
    inv x_set_prop, [x_root], X_RESOURCE_MANAGER, X_STRING, 8
    call arrow_set
    done
fn settings_own
    xr 22, 0, [settings_window], [atoms+A_XSETTINGS_S0], 0
    done
# edi: adds it as four bytes
leaf sb_long
    mov rax, [sb_at]
    mov [rax], edi
    add qword ptr [sb_at], 4
    ret
# rdi, rsi: adds it, filled up to whole numbers
leaf sb_filled
    push rsi
    call sb_str
    pop rsi
    neg esi
    and esi, 3
    mov rax, [sb_at]
    mov dword ptr [rax], 0
    add [sb_at], rsi
    ret
# rdi, rsi: name of a setting, edx: 0 for a number, 1 for a text: begins it
fn setting_begin
    mov rbx, rdi
    mov r12, rsi
    mov edi, r12d
    shl edi, 16
    or edi, edx
    call sb_long
    inv sb_filled, rbx, r12
    mov edi, 1                      # when it has changed
    call sb_long
    inc qword ptr [set_count]
    done
# rdi, rsi: name, rdx, rcx: value, left out when it is empty
fn text_add
    mov r12, rdx
    mov r13, rcx
    test r13, r13
    jz 9f
    mov edx, 1
    call setting_begin
    mov edi, r13d
    call sb_long
    inv sb_filled, r12, r13
9:  done
fn number_add
    mov ebx, edx
    xor edx, edx
    call setting_begin
    mov edi, ebx
    call sb_long
    done
# rdi, rsi: name, flag_text: `true` or `false`
fn flag_add
    mov r12, rdi
    mov r13, rsi
    mov rdi, [flag_text]
    mov rsi, [flag_text+8]
    test rsi, rsi
    jz 9f
    xor ebx, ebx
    if_is rdi, rsi, "true", 1f
    jmp 2f
1:  inc ebx
2:  inv number_add, r12, r13, rbx
9:  done
.section .bss
.balign 8
flag_text: .skip 16

# The pointer where no window says how it should look
fn arrow_set, 2
    cmp dword ptr [op_render], 0
    je 9f
    cmp qword ptr [cur_size], 0
    jne 1f
    call cursor_theme
1:  lit r8, r9, "default"
    ststr rbp+v1, r8, r9
    lit r8, r9, "left_ptr"
    inv cursor_file, [cur_theme], [cur_theme+8], r8, r9
    jnz 2f
    inv cursor_file, [cur_theme], [cur_theme+8], [rbp+v1], [rbp+v1+8]
    jnz 2f
    lit r8, r9, "left_ptr"
    lit rdi, rsi, "Adwaita"
    inv cursor_file, , , r8, r9
    jz 9f
2:  inv cursor_best, rax, rdx, [hand_size]
    jz 9f
    mov rbx, rax
    mov eax, [rbx+16]
    imul eax, [rbx+20]
    cmp eax, 128*128
    ja 9f
    # which kind of picture has colours and transparency
    xr [op_render], 0, 0, 11
    xr [op_render], 1
    mov edi, eax
    call x_reply
    jz 9f
    mov ecx, [rax+8]
    lea rdx, [rax+32]
3:  dec ecx
    js 9f
    add rdx, 28
    cmp byte ptr [rdx-28+5], 32     # bits of a pixel
    jne 3b
    mov rax, 0x000000ff00ff0010     # where red is, and how much of it, and where green is
    cmp [rdx-28+8], rax
    jne 3b
    cmp dword ptr [rdx-28+20], 0x00ff0018 # and what covers
    jne 3b
    mov r12d, [rdx-28]
    # the picture goes there by way of a pixmap
    call x_id
    mov r13d, eax
    mov eax, [rbx+20]
    shl eax, 16
    or eax, [rbx+16]
    mov r15d, eax                   # its size
    xr 53, 32, r13d, [x_root], r15d
    call x_id
    mov r14d, eax
    xr 55, 0, r14d, r13d, 0
    xr_begin 72, 2
    .irp each, r13d, r14d, r15d, 0, 0x2000
    mov edi, \each
    call x_num
    .endr
    mov esi, [rbx+16]
    imul esi, [rbx+20]
    shl esi, 2
    lea rdi, [rbx+36]
    call x_bytes
    xr_end
    call x_id
    mov r14d, eax
    xr [op_render], 4, r14d, r13d, r12d, 0
    call x_id
    mov r12d, eax
    mov ecx, [rbx+28]
    shl ecx, 16
    or ecx, [rbx+24]
    xr [op_render], 27, r12d, r14d, ecx
    xr 2, 0, [x_root], 0x4000, r12d
9:  done
