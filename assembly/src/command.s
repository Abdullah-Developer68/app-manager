# What has to change in a command so that the application opens its windows in the layer.
.include "macros.inc"

.set CHROMIUM, 1
.set FIREFOX, 2
.set OTHER, 0

# Every toolkit has its own way to be told to use X11. Java draws nothing at all without the last one.
strs c_sets, "GDK_BACKEND=x11", "QT_QPA_PLATFORM=xcb", "SDL_VIDEODRIVER=x11", "SDL_VIDEO_DRIVER=x11", "CLUTTER_BACKEND=x11", "ELECTRON_OZONE_PLATFORM_HINT=x11", "MOZ_ENABLE_WAYLAND=0", "WINIT_UNIX_BACKEND=x11", "_JAVA_AWT_WM_NONREPARENTING=1"
# Older Qt programs only scale their text otherwise, or round to whole numbers.
strs c_scaled, "QT_ENABLE_HIGHDPI_SCALING=1", "QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough"
# Settings of the session that would scale the application a second time, and the key to the session's own X11 display. (The layer lets in
# whoever is the same user.)
strs c_unsets, "GDK_SCALE", "GDK_DPI_SCALE", "QT_SCALE_FACTOR", "QT_SCREEN_SCALE_FACTORS", "QT_FONT_DPI", "QT_AUTO_SCREEN_SCALE_FACTOR", "ELM_SCALE", "XAUTHORITY", "WAYLAND_SOCKET"

.section .bss
.balign 8
c_set: .skip VEC_SIZE               # variables to set, as `NAME=value`
c_nowayland: .skip 8                # it must not see the Wayland session at all

# Changes r_words and puts together r_vars, for the layer r_display.
fn start_inside, 4
    inv vec_init, "offset c_set", 16
    mov qword ptr [c_nowayland], 0
    mov ebx, offset c_sets
1:  inv vec_push_str, "offset c_set", [rbx], [rbx+8]
    add rbx, 16
    cmp qword ptr [rbx], 0
    jne 1b
    cmp qword ptr [r_percent], 100
    je 2f
    inv vec_push_str, "offset c_set", [c_scaled], [c_scaled+8]
    inv vec_push_str, "offset c_set", [c_scaled+16], [c_scaled+24]
2:  call sb_begin
    say_ "J2D_UISCALE="
    call sb_factor
    call sb_end
    mov rsi, rax
    inv vec_push_str, "offset c_set"

    call program_at
    mov r12, rax                    # which word the program is, or -1
    cmp rax, -1
    je 8f
    inv word_at, r12
    mov rbx, rax
    mov r13, rdx
    inv path_name, rax, rdx
    if_is rax, rdx, "flatpak", 3f
    jmp 6f
3:  lea rdi, [r12+1]
    call word_at
    if_is rax, rdx, "run", 4f
    jmp 6f
4:  # What a Flatpak may see is decided outside it.
    lea r14, [r12+2]                # what comes after `run`
    mov r13, r14
41: inv word_at, r13
    test rax, rax
    jz 42f
    cmp byte ptr [rax], '-'
    jne 43f
    inc r13
    jmp 41b
42: mov r13, -1                     # it has no name
    xor eax, eax
    jmp 44f
43: inv flatpak_engine, rax, rdx
44: cmp rax, CHROMIUM
    jne 45f
    lea rdi, [r13+1]
    call insert_chromium
    jmp 46f
45: cmp rax, FIREFOX
    je 46f
    lit rsi, rdx, "--env=XDG_SESSION_TYPE=x11"
    inv word_insert, r14
    lit rsi, rdx, "--unset-env=WAYLAND_DISPLAY"
    inv word_insert, r14
46: mov rbx, [c_set+VEC_AT]
    mov r15, [c_set+VEC_LEN]
5:  test r15, r15
    jz 51f
    lit rdi, rsi, "--env="
    inv concat, , , [rbx], [rbx+8]
    mov rsi, rax
    inv word_insert, r14
    add rbx, 16
    dec r15
    jmp 5b
51: lit rsi, rdx, "--nosocket=wayland"
    inv word_insert, r14
    lit rsi, rdx, "--socket=x11"
    inv word_insert, r14
    jmp 8f
6:  # Browsers and what is built on them decide by themselves what to draw on, and are told separately. (They keep the names of the
    # Wayland session: they need them to share the screen.)
    inv engine_of, rbx, r13
    cmp rax, FIREFOX
    je 8f
    cmp rax, CHROMIUM
    jne 7f
    lea rdi, [r12+1]
    call insert_chromium
    jmp 8f
7:  lit rsi, rdx, "XDG_SESSION_TYPE=x11"
    inv vec_push_str, "offset c_set"
    mov qword ptr [c_nowayland], 1
8:  lit rdi, rsi, "DISPLAY="
    inv concat, , , [r_display], [r_display+8]
    mov rsi, rax
    inv vec_push_str, "offset c_set"

    # the variables: the session's without those, and ours
    inv vec_init, "offset r_vars", 8
    mov rbx, [env_at]
9:  mov r12, [rbx]
    test r12, r12
    jz 95f
    add rbx, 8
    mov rdi, r12
    call len0
    mov r13, rax
    inv find_byte, r12, r13, '='
    cmp rax, -1
    cmovne r13, rax
    inv in_table, r12, r13, "offset c_unsets"
    jyes 9b
    cmp qword ptr [c_nowayland], 0
    je 91f
    if_is r12, r13, "WAYLAND_DISPLAY", 9b
91: mov r14, [c_set+VEC_AT]
    mov r15, [c_set+VEC_LEN]
92: test r15, r15
    jz 94f
    cmp [r14+8], r13
    jbe 93f
    mov rax, [r14]
    cmp byte ptr [rax+r13], '='
    jne 93f
    inv str_eq, rax, r13, r12, r13
    jyes 9b
93: add r14, 16
    dec r15
    jmp 92b
94: inv vec_push_q, "offset r_vars", r12
    jmp 9b
95: mov r14, [c_set+VEC_AT]
    mov r15, [c_set+VEC_LEN]
96: test r15, r15
    jz 97f
    inv dup, [r14], [r14+8]
    inv vec_push_q, "offset r_vars", rax
    add r14, 16
    dec r15
    jmp 96b
97: inv vec_push_q, "offset r_vars", 0
    done

# Left to itself Chromium goes by the names of the session, and ends if it cannot reach that. rdi: where
leaf insert_chromium
    lit rsi, rdx, "--ozone-platform=x11"
    jmp word_insert

# Adds our scale as `1.25`.
fn sb_factor
    mov rax, [r_percent]
    xor edx, edx
    mov ecx, 100
    div rcx
    mov rbx, rdx
    inv sb_num, rax
    test ebx, ebx
    jz 9f
    mov dil, '.'
    call sb_char
    mov eax, ebx
    xor edx, edx
    mov ecx, 10
    div ecx
    mov ebx, edx
    inv sb_num, rax
    test ebx, ebx
    jz 9f
    inv sb_num, rbx
9:  done

# rdi: which → rax, rdx: this word of the command, or 0
fn word_at
    cmp rdi, [r_words+VEC_LEN]
    jae 9f
    mov rax, [r_words+VEC_AT]
    mov rbx, [rax+rdi*8]
    mov rdi, rbx
    call len0
    mov rdx, rax
    mov rax, rbx
    test rax, rax
    done
9:  no
# rdi: where, rsi, rdx: a new word
fn word_insert
    mov rbx, rdi
    inv dup, rsi, rdx
    mov r12, rax
    inv vec_push_q, "offset r_words", 0
    mov rax, [r_words+VEC_AT]
    mov rcx, [r_words+VEC_LEN]
1:  dec rcx
    cmp rcx, rbx
    jbe 2f
    mov rdx, [rax+rcx*8-8]
    mov [rax+rcx*8], rdx
    jmp 1b
2:  mov [rax+rbx*8], r12
    done

# → rax: which word is the program in a command that may begin with `env NAME=value …`, or -1
fn program_at
    xor ebx, ebx
    inv word_at, 0
    inv path_name, rax, rdx
    if_is rax, rdx, "env", 1f
    jmp 2f
1:  inc ebx
2:  inv word_at, rbx
    jz 9f
    cmp byte ptr [rax], '/'
    je 3f
    inv find_byte, rax, rdx, '='
    cmp rax, -1
    jne 1b
3:  mov rax, rbx
    done
9:  mov rax, -1
    done

# ---- browser engines, told by the files next to the program ----
# rdi, rsi: folder → rax: CHROMIUM, FIREFOX or OTHER
fn engine_in
    mov r12, rdi
    mov r13, rsi
    lit rdx, rcx, "chrome_100_percent.pak"
    call join
    inv exists, rax, rdx
    mov eax, CHROMIUM
    jyes 9f
    lit rdx, rcx, "libxul.so"
    inv join, r12, r13
    inv exists, rax, rdx
    mov eax, FIREFOX
    jyes 9f
    xor eax, eax
9:  done
# rdi, rsi: program → rax: the same
fn engine_of
    call find_program
    test rax, rax
    jz 9f
    inv realpath, rax, rdx
    test rax, rax
    jz 9f
    mov r12, rax
    mov r13, rdx
    # (`code` is a script one folder below the program)
    mov ebx, 2
1:  inv path_parent, r12, r13
    mov r12, rax
    mov r13, rdx
    # not in a folder everybody uses, such as /opt
    cmp r13, 2
    jb 9f
    lea rdi, [r12+1]
    lea rsi, [r13-1]
    mov dl, '/'
    call find_byte
    cmp rax, -1
    je 9f
    inv engine_in, r12, r13
    test eax, eax
    jnz 8f
    dec ebx
    jnz 1b
9:  xor eax, eax
8:  done

# rdi, rsi: the name of a Flatpak → rax: the same: its program is somewhere in the top folders, under any name
fn flatpak_engine, 6
    mov r12, rdi
    mov r13, rsi
    lit rdx, rcx, "flatpak"
    inv join, [data], [data+8]
    call 7f
    jnz 2f
    lit rax, rdx, "/var/lib/flatpak"
    call 7f
    jz 9f
2:  # level by level
    mov r12, rax
    mov r13, rdx
    mov edi, 16
    call vec_new
    mov rbx, rax
    inv vec_push_str, rbx, r12, r13
    mov r15d, 4
3:  mov r12, [rbx+VEC_AT]
    mov r13, [rbx+VEC_LEN]
    test r13, r13
    jz 9f
31: inv engine_in, [r12], [r12+8]
    test eax, eax
    jnz 8f
    add r12, 16
    dec r13
    jnz 31b
    dec r15d
    jz 9f
    mov edi, 16
    call vec_new
    mov [rbp+v0], rax
    mov r12, [rbx+VEC_AT]
    mov r13, [rbx+VEC_LEN]
4:  inv read_dir, [r12], [r12+8]
    test rax, rax
    jz 6f
    mov rbx, [rax+VEC_AT]
    mov r14, [rax+VEC_LEN]
5:  test r14, r14
    jz 6f
    if_is [rbx], [rbx+8], "share", 51f
    inv entry_is_dir, [r12], [r12+8], rbx
    jno 51f
    inv join, [r12], [r12+8], [rbx], [rbx+8]
    mov rsi, rax
    inv vec_push_str, [rbp+v0]
51: add rbx, DIR_BYTES
    dec r14
    jmp 5b
6:  add r12, 16
    dec r13
    jnz 4b
    mov rbx, [rbp+v0]
    jmp 3b
7:  # rax, rdx: an installation → its files of this app, if they are there
    lit rdi, rsi, "app"
    xchg rdi, rax
    xchg rsi, rdx
    mov rcx, rdx
    mov rdx, rax
    call join
    inv join, rax, rdx, r12, r13
    mov rdi, rax
    mov rsi, rdx
    lit rdx, rcx, "current/active/files"
    call join
    mov [rbp+v2], rax
    mov [rbp+v3], rdx
    inv exists, rax, rdx
    mov rax, [rbp+v2]
    mov rdx, [rbp+v3]
    ret
9:  xor eax, eax
8:  done
