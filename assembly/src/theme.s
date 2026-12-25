# Colours, and what the desktop and the user want the window to look like.
.include "macros.inc"
.include "ui.inc"
.set J_TEXT, 24

.section .bss
.balign 16
.globl pal, dark, desk_dark, desk_font, desk_icons, accent, pref_look, pref_glass, pref_data, pref_details, buttons_left, buttons_right
pal: .skip 4*P_COUNT
dark: .skip 4                       # the window is dark
desk_dark: .skip 4                  # the desktop is
.balign 8
desk_font: .skip 16
accent: .skip 8                     # for dark and for light windows
pref_look: .skip 4                  # 0 as the desktop, 1 dark, 2 light
pref_glass: .skip 4                 # 0 frosted, 1 clear, 2 solid
pref_data: .skip 4                  # what the dialog starts on: delete the data too
pref_details: .skip 4
buttons_left: .skip 4               # of the window: up to three, a byte each: 1 put away, 2 as large as the screen, 3 close
buttons_right: .skip 4

.section .rodata
.balign 4
pal_dark:
    .long 0x800E0F11, 0x5C08090A, 0xF71B1C1F, 0x0EFFFFFF, 0x17FFFFFF, 0x11FFFFFF, 0x33FFFFFF
    .long 0xF0FFFFFF, 0xADFFFFFF, 0x80FFFFFF, 0x0FFFFFFF, 0x1AFFFFFF, 0, 0xFF0B0B0C, 0xFFFF6B6B, 0xFFF2B85A, 0x85000000
pal_light:
    .long 0xBDF1F2F4, 0x85FFFFFF, 0xFAFAFAFB, 0xB3FFFFFF, 0x17000000, 0x12000000, 0xE6FFFFFF
    .long 0xE6000000, 0xA3000000, 0x8C000000, 0x0B000000, 0x14000000, 0, 0xFFFFFFFF, 0xFFC62828, 0xFF8A5A00, 0x571A1C20
strs accent_names, "Green", "Orange", "Red", "Purple", "Grey"
.section .rodata
.balign 8
accents: .long 0xFF6FD8A8, 0xFF147A50, 0xFFFFB46B, 0xFFA85308
    .long 0xFFF5A3B5, 0xFFA83A58    # (rose, so that it is not taken for the red of deletion)
    .long 0xFFC4A5FF, 0xFF6B3FC4, 0xFFD3D8E0, 0xFF414853, 0xFF7CC4FF, 0xFF0A66B5
strs weight_words, "Regular", "Medium", "Semi-Bold", "Bold", "Light"
strs button_words, "minimize", "maximize", "close"

# What the desktop looks like
fn theme_read, 8
    lit rdi, rsi, "org.gnome.desktop.interface"
    call settings
    mov r12, rax
    mov r13, rdx
    # `Inter Medium 10`: the size and the weight are not part of the family
    lit rdx, rcx, "font-name"
    inv setting, r12, r13
    mov [rbp+v0], rax
    mov r15, rax                    # its end
    lea rdi, [rbp+v3]
    inv cursor_init, , rax, rdx
1:  lea rdi, [rbp+v3]
    call next_word
    jno 2f
    mov rbx, rax
    mov r14, rdx
    inv parse_decimal, rbx, r14
    jyes 2f
    inv in_table, rbx, r14, "offset weight_words"
    jyes 2f
    lea r15, [rbx+r14]
    jmp 1b
2:  sub r15, [rbp+v0]
    jnz 3f
    lit rax, r15, "Inter"
    mov [rbp+v0], rax
3:  inv dup, [rbp+v0], r15
    ststr desk_font, rax, rdx
    # (other desktops may leave this one behind, and say something else)
    mov dword ptr [desk_dark], 0
    call on_gnome
    jno 4f
    lit rdx, rcx, "color-scheme"
    inv setting, r12, r13
    if_is rax, rdx, "prefer-dark", 31f
    jmp 4f
31: mov dword ptr [desk_dark], 1
4:  # the accent of a Zorin theme: `ZorinGreen-Dark`
    lit rdx, rcx, "gtk-theme"
    inv setting, r12, r13
    mov rbx, rax
    mov r14, rdx
    mov r15d, offset accents+40
    if_starts rbx, r14, "Zorin", 41f
    jmp 5f
41: add rbx, 5
    sub r14, 5
    inv find_byte, rbx, r14, '-'
    cmp rax, -1
    cmovne r14, rax
    mov r12d, offset accent_names
    mov r13d, offset accents
42: cmp qword ptr [r12], 0
    je 5f
    inv str_eq, rbx, r14, [r12], [r12+8]
    jyes 43f
    add r12, 16
    add r13, 8
    jmp 42b
43: mov r15, r13
5:  mov rax, [r15]
    mov [accent], rax
    # `appmenu:minimize,maximize,close`
    mov dword ptr [buttons_left], 0
    mov dword ptr [buttons_right], 0x030201
    lit rdi, rsi, "org.gnome.desktop.wm.preferences"
    call settings
    lit r8, r9, "button-layout"
    inv setting, rax, rdx, r8, r9
    test rdx, rdx
    jz 9f
    mov dword ptr [buttons_right], 0
    mov r12, rax
    mov r13, rdx
    inv find_byte, r12, r13, ':'
    mov r14, rax
    cmp rax, -1
    jne 6f
    mov r14, r13
6:  inv buttons_of, r12, r14
    mov [buttons_left], eax
    lea rdi, [r12+r14+1]
    mov rsi, r13
    sub rsi, r14
    dec rsi
    jle 9f
    call buttons_of
    mov [buttons_right], eax
9:  done
# rdi, rsi: `minimize,close` → eax: a byte for each
fn buttons_of, 6
    mov rdx, rsi
    mov rsi, rdi
    lea rdi, [rbp+v3]
    call cursor_init
    xor ebx, ebx
    xor r12d, r12d
1:  lea rdi, [rbp+v3]
    mov dl, ','
    call next_part
    jno 9f
    mov r13, rax
    mov r14, rdx
    mov r15d, offset button_words
2:  cmp qword ptr [r15], 0
    je 1b
    inv str_eq, r13, r14, [r15], [r15+8]
    jyes 3f
    add r15, 16
    jmp 2b
3:  mov eax, r15d
    sub eax, offset button_words
    shr eax, 4
    inc eax
    mov ecx, r12d
    shl eax, cl
    or ebx, eax
    add r12d, 8
    cmp r12d, 24
    jb 1b
9:  mov eax, ebx
    done
# → yes on GNOME
fn on_gnome, 4
    mov edi, offset current_desktop
    call getenv
    test rax, rax
    jz 9f
    lea rdi, [rbp+v3]
    inv cursor_init, , rax, rdx
1:  lea rdi, [rbp+v3]
    mov dl, ':'
    call next_part
    jno 9f
    if_is rax, rdx, "GNOME", 8f
    jmp 1b
8:  yes
9:  no
.section .rodata
current_desktop: .asciz "XDG_CURRENT_DESKTOP"

# Puts the colours together for what was chosen
fn palette
    mov eax, [pref_look]
    cmp eax, 1
    jb 1f
    mov ecx, 0
    sete cl
    jmp 2f
1:  mov ecx, [desk_dark]
2:  mov [dark], ecx
    mov esi, offset pal_light
    test ecx, ecx
    jz 3f
    mov esi, offset pal_dark
3:  mov edi, offset pal
    mov ecx, P_COUNT
    rep movsd
    mov eax, [accent+4]
    cmp dword ptr [dark], 0
    cmovne eax, [accent]
    mov [pal+P_ACCENT], eax
    # what is behind clear glass shows through unblurred on GNOME, so the wash has to do the calming
    mov eax, [pref_glass]
    cmp eax, 1
    jb 9f
    mov byte ptr [pal+P_WINDOW+3], 255
    ja 9f
    mov byte ptr [pal+P_WINDOW+3], 214
9:  done

# edi: a colour, xmm0: how much of its opacity (may be above 1) → eax
leaf faded
    mov eax, edi
    shr eax, 24
    cvtsi2ss xmm1, eax
    mulss xmm0, xmm1
    minss xmm0, [t_255]
    cvtss2si eax, xmm0
    shl eax, 24
    and edi, 0xffffff
    or eax, edi
    ret
.section .rodata
.balign 4
t_255: .float 255

# ---- what the user chose ----
strs look_names, "System", "Dark", "Light"
strs glass_names, "Frosted", "Clear", "Solid"
.section .rodata
own_prefs: .ascii "app-manager-asm/settings.json"
.set OWN_PREFS, . - own_prefs
other_prefs: .ascii "app-manager/settings.json"
.set OTHER_PREFS, . - other_prefs
fn prefs_load
    mov dword ptr [pref_look], 0
    mov dword ptr [pref_glass], 0
    mov dword ptr [pref_data], 0
    mov dword ptr [pref_details], 1
    inv join, [config], [config+8], "offset own_prefs", OWN_PREFS
    inv read_file, rax, rdx
    test rax, rax
    jnz 1f
    # the first time: as in the other App Manager
    inv join, [config], [config+8], "offset other_prefs", OTHER_PREFS
    inv read_file, rax, rdx
    test rax, rax
    jz 9f
1:  inv json_parse, rax, rdx
    test rax, rax
    jz 9f
    mov rbx, rax
    lit rsi, rdx, "appearance"
    mov ecx, offset look_names
    call 5f
    mov [pref_look], eax
    lit rsi, rdx, "glass"
    mov ecx, offset glass_names
    call 5f
    mov [pref_glass], eax
    lit rsi, rdx, "with_data"
    inv json_get, rbx
    test rax, rax
    jz 2f
    mov rdx, [rax+J_TEXT]           # `true` or `false`
    xor ecx, ecx
    cmp byte ptr [rdx], 't'
    sete cl
    mov [pref_data], ecx
2:  lit rsi, rdx, "details"
    inv json_get, rbx
    test rax, rax
    jz 9f
    mov rdx, [rax+J_TEXT]
    xor ecx, ecx
    cmp byte ptr [rdx], 'f'
    setne cl
    mov [pref_details], ecx
9:  done
5:  mov r14, rcx
    sub rsp, 8
    inv json_get_text, rbx
    add rsp, 8
    mov r12, rax
    mov r13, rdx
    mov r15, r14
6:  cmp qword ptr [r15], 0
    je 7f
    sub rsp, 8
    inv str_eq, r12, r13, [r15], [r15+8]
    lea rsp, [rsp+8]
    jnz 8f
    add r15, 16
    jmp 6b
7:  xor eax, eax
    ret
8:  mov rax, r15
    sub rax, r14
    shr eax, 4
    ret
fn prefs_save
    call sb_begin
    say_ "{\n  \"appearance\": \""
    mov eax, [pref_look]
    shl eax, 4
    inv sb_str, [look_names+rax], [look_names+rax+8]
    say_ "\",\n  \"glass\": \""
    mov eax, [pref_glass]
    shl eax, 4
    inv sb_str, [glass_names+rax], [glass_names+rax+8]
    say_ "\",\n  \"with_data\": "
    mov eax, [pref_data]
    call 5f
    say_ ",\n  \"details\": "
    mov eax, [pref_details]
    call 5f
    say_ "\n}"
    call sb_end
    mov r12, rax
    mov r13, rdx
    inv join, [config], [config+8], "offset own_prefs", OWN_PREFS
    mov rbx, rax
    mov r14, rdx
    inv path_parent, rbx, r14
    inv mkdirs, rax, rdx
    inv write_file, rbx, r14, r12, r13, 0
    done
5:  sub rsp, 8
    test eax, eax
    jz 6f
    say_ "true"
    add rsp, 8
    ret
6:  say_ "false"
    add rsp, 8
    ret
