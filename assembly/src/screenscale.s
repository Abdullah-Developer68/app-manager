# The scale of the whole screen, through GNOME's display service. It is changed for the session only: what is chosen in Settings stays
# chosen, and counts again after the application has closed, at the latest after the next login.
.include "macros.inc"

.section .bss
.balign 8
.globl g_areas
g_serial: .skip 8
g_monitors: .skip 8
g_areas: .skip 8
g_more: .skip 8                     # the service's own properties
g_logical: .skip 8                  # positions count units, not pixels
rec_fd: .skip 8                     # the record, locked
rec_before: .skip VEC_SIZE          # the scales from before: name, scale as text
rec_users: .skip VEC_SIZE           # who asked for another, in the order they started: process, when it started, its scale

# a screen and where it goes
.set PL_X, 0
.set PL_Y, 8
.set PL_W, 16
.set PL_H, 24
.set PL_NW, 32
.set PL_NH, 40
.set PL_NX, 48
.set PL_NY, 56
.set PL_SCALE, 64                   # the new one, see gvariant.s
.set PL_MODE, 72
.set PL_DONE, 80
.set PL_BYTES, 88

.section .rodata
.balign 8
nearby: .double 0.13                  # (1.75 is not possible on every screen; 1.739 is as good)
half: .double 0.5

# Asks for the screens as they are now → yes, or no with an `error`
fn screens_read
    lit rdi, rsi, "org.gnome.Mutter.DisplayConfig"
    lit rdx, rcx, "/org/gnome/Mutter/DisplayConfig"
    lit r8, r9, "org.gnome.Mutter.DisplayConfig.GetCurrentState"
    call bus_begin
    call bus_ask
    jz 9f
    mov rbx, rax
    inv gv_item, rbx, 0
    mov [g_serial], rax
    inv gv_item, rbx, 1
    mov [g_monitors], rax
    inv gv_item, rbx, 3
    mov [g_more], rax
    lit rsi, rdx, "layout-mode"
    inv gv_get, rax
    xor ecx, ecx
    test rax, rax
    jz 1f
    movsd xmm0, [rax+GV_NUM]
    cvttsd2si rax, xmm0
    cmp rax, 1
    sete cl
1:  mov [g_logical], rcx
    inv gv_item, rbx, 2
    mov [g_areas], rax
    test rax, rax
    jz 9f
    yes
9:  no

# rdi: screen (one of g_areas) → rax, rdx: the name of its monitor, such as `eDP-1`
fn area_name
    inv gv_item, rdi, 5
    inv gv_item, rax, 0
    inv gv_item, rax, 0
    jz 9f
    mov rdx, [rax+GV_TEXT+8]
    mov rax, [rax+GV_TEXT]
    done
9:  no
# rdi: monitor's name as in an area (four texts) → rax: its current mode, or 0
fn mode_of
    inv gv_item, rdi, 0
    jz 9f
    mov r12, [rax+GV_TEXT]
    mov r13, [rax+GV_TEXT+8]
    xor r14d, r14d
1:  inv gv_item, [g_monitors], r14
    jz 9f
    mov rbx, rax
    inc r14
    inv gv_item, rbx, 0
    inv gv_item, rax, 0
    jz 1b
    inv str_eq, [rax+GV_TEXT], [rax+GV_TEXT+8], r12, r13
    jno 1b
    inv gv_item, rbx, 1
    mov r12, rax
    xor r14d, r14d
2:  inv gv_item, r12, r14
    jz 9f
    mov rbx, rax
    inc r14
    inv gv_item, rbx, 6
    lit rsi, rdx, "is-current"
    inv gv_get, rax
    jz 2b
    cmp byte ptr [rax+GV_KIND], 't'
    jne 2b
    mov rax, rbx
    test rax, rax
    done
9:  no

# rdi: area, xmm0: scale for every screen, or 0: that from before → xmm0: what is wanted for this one. yes if there is one
fn wanted_for, 1
    movsd [rbp+v0], xmm0
    xorpd xmm1, xmm1
    ucomisd xmm0, xmm1
    jne 8f
    call area_name
    mov r12, rax
    mov r13, rdx
    mov rbx, [rec_before+VEC_AT]
    mov r14, [rec_before+VEC_LEN]
1:  test r14, r14
    jz 9f
    inv str_eq, [rbx], [rbx+8], r12, r13
    jyes 2f
    add rbx, 32
    dec r14
    jmp 1b
2:  inv gv_number, [rbx+16], [rbx+24]
    movsd [rbp+v0], xmm0
8:  movsd xmm0, [rbp+v0]
    yes
9:  no

# xmm0: as above → yes if all screens are at their wanted scale
fn all_at, 1
    movsd [rbp+v0], xmm0
    xor r14d, r14d
1:  inv gv_item, [g_areas], r14
    jz 8f
    mov rbx, rax
    inc r14
    movsd xmm0, [rbp+v0]
    inv wanted_for, rbx
    jno 1b
    inv gv_item, rbx, 2
    movsd xmm1, [rax+GV_NUM]
    subsd xmm0, xmm1
    andpd xmm0, [no_sign]
    comisd xmm0, [nearby]
    jb 1b
    no
8:  yes

# xmm0: a length in pixels, xmm1: scale → rax: the same in the units positions are counted in
leaf in_units
    cmp qword ptr [g_logical], 0
    je 1f
    divsd xmm0, xmm1
1:  addsd xmm0, [half]
    cvttsd2si rax, xmm0
    ret

# xmm0: as above: gives every screen its wanted scale, or the nearest it supports → yes, or no with an `error`
fn screens_apply, 10
    .set s_want, v0
    .set s_places, v1
    .set s_area, v2
    .set s_mode, v3
    .set s_W, v4
    .set s_H, v5
    .set s_now, v6
    movsd [rbp+s_want], xmm0
    inv vec_new, PL_BYTES
    mov [rbp+s_places], rax
    xor r14d, r14d
1:  inv gv_item, [g_areas], r14
    jz 4f
    mov [rbp+s_area], rax
    inc r14
    inv gv_item, rax, 5
    inv gv_item, rax, 0
    inv mode_of, rax
    jnz 11f
    fail_ "A screen without a mode"
11: mov [rbp+s_mode], rax
    inv gv_item, [rbp+s_area], 2
    movsd xmm0, [rax+GV_NUM]
    movsd [rbp+s_now], xmm0
    movsd xmm0, [rbp+s_want]
    inv wanted_for, [rbp+s_area]
    jyes 12f
    movsd xmm0, [rbp+s_now]
12: movapd xmm3, xmm0
    # the nearest
    inv gv_item, [rbp+s_mode], 5
    mov r12, rax
    xor ebx, ebx
    xor r15d, r15d
    movsd xmm4, [hundred]
2:  inv gv_item, r12, rbx
    jz 3f
    inc rbx
    movsd xmm0, [rax+GV_NUM]
    subsd xmm0, xmm3
    andpd xmm0, [no_sign]
    comisd xmm0, xmm4
    jae 2b
    movapd xmm4, xmm0
    mov r15, rax
    jmp 2b
3:  comisd xmm4, [nearby]
    jbe 31f
    fail_ "This screen does not support the scale"
31: inv vec_push, [rbp+s_places]
    mov r13, rax
    mov [r13+PL_SCALE], r15
    mov rax, [rbp+s_mode]
    mov [r13+PL_MODE], rax
    inv gv_int, [rbp+s_area], 0
    mov [r13+PL_X], rax
    inv gv_int, [rbp+s_area], 1
    mov [r13+PL_Y], rax
    inv gv_int, [rbp+s_mode], 1
    mov [rbp+s_W], rax
    inv gv_int, [rbp+s_mode], 2
    mov [rbp+s_H], rax
    inv gv_int, [rbp+s_area], 3
    test al, 1
    jz 32f
    mov rax, [rbp+s_W]              # turned
    xchg rax, [rbp+s_H]
    mov [rbp+s_W], rax
32: .irp which, W, H
    cvtsi2sd xmm0, qword ptr [rbp+s_\which]
    movsd xmm1, [rbp+s_now]
    call in_units
    mov [r13+PL_\which], rax
    cvtsi2sd xmm0, qword ptr [rbp+s_\which]
    movsd xmm1, [r15+GV_NUM]
    call in_units
    mov [r13+PL_N\which], rax
    .endr
    jmp 1b
4:  inv arrange, [rbp+s_places], 0, 1
    inv arrange, [rbp+s_places], 8, 2
    lit rdi, rsi, "org.gnome.Mutter.DisplayConfig"
    lit rdx, rcx, "/org/gnome/Mutter/DisplayConfig"
    lit r8, r9, "org.gnome.Mutter.DisplayConfig.ApplyMonitorsConfig"
    call bus_begin
    mov rax, [g_serial]
    arg_str [rax+GV_TEXT], [rax+GV_TEXT+8]
    arg_lit "1"                     # for now only
    call sb_begin
    mov dil, '['
    call sb_char
    mov rax, [rbp+s_places]
    mov rbx, [rax+VEC_AT]
    xor r14d, r14d
5:  inv gv_item, [g_areas], r14
    jz 7f
    mov r12, rax
    test r14, r14
    jz 51f
    say_ ", "
51: inc r14
    mov dil, '('
    call sb_char
    inv sb_num, [rbx+PL_NX]
    say_ ", "
    inv sb_num, [rbx+PL_NY]
    say_ ", "
    mov rax, [rbx+PL_SCALE]
    inv sb_str, [rax+GV_TEXT], [rax+GV_TEXT+8]
    say_ ", "
    inv gv_item, r12, 3
    inv sb_str, [rax+GV_TEXT], [rax+GV_TEXT+8]
    inv gv_item, r12, 4
    cmp byte ptr [rax+GV_KIND], 't'
    je 52f
    say_ ", false, ["
    jmp 53f
52: say_ ", true, ["
53: inv gv_item, r12, 5
    mov r12, rax
    xor r13d, r13d
6:  inv gv_item, r12, r13
    jz 62f
    mov r15, rax
    test r13, r13
    jz 61f
    say_ ", "
61: inc r13
    say_ "("
    inv gv_item, r15, 0
    inv sb_gv_text, rax
    say_ ", "
    inv mode_of, r15
    inv gv_item, rax, 0
    inv sb_gv_text, rax
    say_ ", @a{sv} {})"
    jmp 6b
62: say_ "])"
    add rbx, PL_BYTES
    jmp 5b
7:  mov dil, ']'
    call sb_char
    call sb_end
    inv argv_add, rax, rdx
    # the way positions are counted stays as it is
    call sb_begin
    say_ "{"
    lit rsi, rdx, "supports-changing-layout-mode"
    inv gv_get, [g_more]
    jz 8f
    lit rsi, rdx, "layout-mode"
    inv gv_get, [g_more]
    jz 8f
    mov rbx, rax
    say_ "'layout-mode': <uint32 "
    inv sb_str, [rbx+GV_TEXT], [rbx+GV_TEXT+8]
    say_ ">"
8:  say_ "}"
    call sb_end
    inv argv_add, rax, rdx
    call bus_ask
    jz 9f
    yes
9:  no

# rdi: a text, see gvariant.s, or 0: adds it as gdbus reads it
fn sb_gv_text
    mov rbx, rdi
    mov dil, 39
    call sb_char
    test rbx, rbx
    jz 4f
    mov r12, [rbx+GV_TEXT]
    mov r13, [rbx+GV_TEXT+8]
1:  test r13, r13
    jz 4f
    movzx ebx, byte ptr [r12]
    inc r12
    dec r13
    cmp bl, 39
    je 2f
    cmp bl, 92
    jne 3f
2:  mov dil, 92
    call sb_char
3:  mov edi, ebx
    call sb_char
    jmp 1b
4:  mov dil, 39
    call sb_char
    done

# Where screens of a new size go so that those next to each other still touch.
# rdi: list of places, rsi: 0 from left to right, 8 from top to bottom, rdx: a number to mark those that are done
fn arrange, 4
    .set a_n, v0
    .set a_mark, v1
    .set a_end, v2
    mov r12, [rdi+VEC_AT]
    mov rax, [rdi+VEC_LEN]
    imul rax, rax, PL_BYTES
    add rax, r12
    mov [rbp+a_end], rax
    mov r13, rsi
    mov [rbp+a_mark], rdx
1:  # the first one that is left
    xor ebx, ebx
    mov rax, r12
2:  cmp rax, [rbp+a_end]
    jae 4f
    mov rcx, [rbp+a_mark]
    cmp [rax+PL_DONE], rcx
    jae 3f
    test rbx, rbx
    jz 21f
    mov rcx, [rax+r13]
    cmp rcx, [rbx+r13]
    jge 3f
21: mov rbx, rax
3:  add rax, PL_BYTES
    jmp 2b
4:  test rbx, rbx
    jz 9f
    mov rcx, [rbp+a_mark]
    mov [rbx+PL_DONE], rcx
    # flush with others: behind them
    xor r14d, r14d                  # found one
    xor r15d, r15d                  # its end
    mov rax, r12
5:  cmp rax, [rbp+a_end]
    jae 7f
    mov rcx, [rax+r13+PL_W]
    test rcx, rcx
    jz 6f
    add rcx, [rax+r13]
    cmp rcx, [rbx+r13]
    jne 6f
    mov rcx, [rax+r13+PL_NX]
    add rcx, [rax+r13+PL_NW]
    test r14d, r14d
    jz 51f
    cmp rcx, r15
    jle 6f
51: mov r15, rcx
    mov r14d, 1
6:  add rax, PL_BYTES
    jmp 5b
7:  test r14d, r14d
    jnz 8f
    # not flush with another: it keeps its share of the distance
    cvtsi2sd xmm0, qword ptr [rbx+r13]
    cvtsi2sd xmm1, qword ptr [rbx+r13+PL_NW]
    mulsd xmm0, xmm1
    mov rcx, [rbx+r13+PL_W]
    mov edx, 1
    cmp rcx, 1
    cmovl rcx, rdx
    cvtsi2sd xmm1, rcx
    divsd xmm0, xmm1
    cvtsd2si r15, xmm0
8:  mov [rbx+r13+PL_NX], r15
    jmp 1b
9:  done

# ---- who changed the scale, and from what: shared by all running applications of this kind ----
.section .rodata
v_runtime: .asciz "XDG_RUNTIME_DIR"
# Reads the record and locks it until rec_save. Leaves out users that have crashed. → yes, or no with an `error`
fn rec_open, 8
    mov edi, offset v_runtime
    call getenv
    test rax, rax
    jnz 1f
    fail_ "There is no XDG_RUNTIME_DIR"
1:  mov rdi, rax
    mov rsi, rdx
    lit rdx, rcx, "app-manager-asm"
    call join
    mov r12, rax
    mov r13, rdx
    inv mkdirs, r12, r13
    lit rdx, rcx, "screen"
    inv join, r12, r13
    mov r12, rax
    mov r13, rdx
    inv sys_open, r12, r13, 0x42, 0600
    jns 2f
    fail_ "The record of the screen's scale could not be opened"
2:  mov [rec_fd], rax
3:  mov rdi, [rec_fd]
    mov esi, 2                      # LOCK_EX
    sys 73
    cmp rax, -4
    je 3b
    inv vec_init, "offset rec_before", 32
    inv vec_init, "offset rec_users", 32
    inv read_file, r12, r13
    test rax, rax
    jz 9f
    lea rdi, [rbp+v7]
    mov rsi, rax
    call cursor_init
4:  lea rdi, [rbp+v7]
    call next_line
    jno 9f
    mov rsi, rax
    lea rdi, [rbp+v4]
    call cursor_init
    lea rdi, [rbp+v4]
    call next_word
    jno 4b
    if_is rax, rdx, "before", 5f
    lea rdi, [rbp+v4]
    call next_word
    jno 4b
    inv parse_num, rax, rdx
    mov r14, rax
    lea rdi, [rbp+v4]
    call next_word
    jno 4b
    inv parse_num, rax, rdx
    mov r15, rax
    inv start_time, r14
    cmp rax, r15
    jne 4b
    lea rdi, [rbp+v4]
    call next_word
    jno 4b
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    inv vec_push, "offset rec_users"
    mov [rax], r14
    mov [rax+8], r15
    jmp 6f
5:  lea rdi, [rbp+v4]
    call next_word
    jno 4b
    mov r14, rax
    mov r15, rdx
    lea rdi, [rbp+v4]
    call next_word
    jno 4b
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    inv vec_push, "offset rec_before"
    mov [rax], r14
    mov [rax+8], r15
6:  mov rcx, [rbp+v0]
    mov [rax+16], rcx
    mov rcx, [rbp+v1]
    mov [rax+24], rcx
    jmp 4b
9:  yes

fn rec_save
    call sb_begin
    mov rbx, [rec_before+VEC_AT]
    mov r12, [rec_before+VEC_LEN]
1:  test r12, r12
    jz 2f
    say_ "before "
    inv sb_str, [rbx], [rbx+8]
    mov dil, 32
    call sb_char
    inv sb_str, [rbx+16], [rbx+24]
    mov dil, 10
    call sb_char
    add rbx, 32
    dec r12
    jmp 1b
2:  mov rbx, [rec_users+VEC_AT]
    mov r12, [rec_users+VEC_LEN]
3:  test r12, r12
    jz 4f
    say_ "user "
    inv sb_num, [rbx]
    mov dil, 32
    call sb_char
    inv sb_num, [rbx+8]
    mov dil, 32
    call sb_char
    inv sb_str, [rbx+16], [rbx+24]
    mov dil, 10
    call sb_char
    add rbx, 32
    dec r12
    jmp 3b
4:  call sb_end
    mov r12, rax
    mov r13, rdx
    mov rdi, [rec_fd]
    xor esi, esi
    sys 77                          # ftruncate
    mov rdi, [rec_fd]
    xor esi, esi
    xor edx, edx
    sys 8                           # lseek
    inv write_all, [rec_fd], r12, r13
    call rec_close
    done
leaf rec_close
    mov rdi, [rec_fd]
    jmp sys_close

# rdi: process → rax: when it was started: tells it from a later one with the same number. -1 if it is not there
fn start_time, 3
    mov rbx, rdi
    call sb_begin
    say_ "/proc/"
    inv sb_num, rbx
    say_ "/stat"
    call sb_end
    inv read_file, rax, rdx
    test rax, rax
    jz 9f
    mov r12, rax
    mov r13, rdx
    inv find_last, r12, r13, ')'
    cmp rax, -1
    je 9f
    lea rsi, [r12+rax+1]
    mov rdx, r13
    sub rdx, rax
    dec rdx
    lea rdi, [rbp+v2]
    call cursor_init
    mov ebx, 20
1:  lea rdi, [rbp+v2]
    call next_word
    jno 9f
    dec ebx
    jnz 1b
    inv parse_num, rax, rdx
    done
9:  mov rax, -1
    done

# Gives the whole screen our scale, until screen_undo → yes, or no with an `error`
fn screen_change, 2
    call rec_open
    jno 9f
    call screens_read
    jno 8f
    cvtsi2sd xmm0, qword ptr [r_percent]
    divsd xmm0, [hundred]
    movsd [rbp+v0], xmm0
    call all_at
    mov r12, rax
    cmp qword ptr [rec_users+VEC_LEN], 0
    jne 3f
    # After a crash the record still knows the scale from before.
    cmp qword ptr [rec_before+VEC_LEN], 0
    je 1f
    test r12, r12
    jnz 3f
1:  inv vec_init, "offset rec_before", 32
    xor r14d, r14d
2:  inv gv_item, [g_areas], r14
    jz 3f
    mov rbx, rax
    inc r14
    inv area_name, rbx
    jz 2b
    mov r13, rax
    mov r15, rdx
    inv vec_push, "offset rec_before"
    mov [rax], r13
    mov [rax+8], r15
    mov r13, rax
    inv gv_item, rbx, 2
    mov rcx, [rax+GV_TEXT]
    mov [r13+16], rcx
    mov rcx, [rax+GV_TEXT+8]
    mov [r13+24], rcx
    jmp 2b
3:  call getpid
    mov rbx, rax
    inv vec_push, "offset rec_users"
    mov r13, rax
    mov [r13], rbx
    inv start_time, rbx
    mov [r13+8], rax
    call sb_begin
    mov rax, [r_percent]
    xor edx, edx
    mov ecx, 100
    div rcx
    push rdx
    push rdx
    inv sb_num, rax
    mov dil, '.'
    call sb_char
    pop rdi
    pop rdi
    mov esi, 2
    call sb_num_pad
    call sb_end
    mov [r13+16], rax
    mov [r13+24], rdx
    test r12, r12
    jnz 4f
    movsd xmm0, [rbp+v0]
    call screens_apply
    jno 8f
4:  call rec_save
    yes
8:  call rec_close
9:  no

fn screen_undo, 4
    call rec_open
    jno 9f
    call getpid
    mov r12, rax
    mov qword ptr [rbp+v0], 0       # our scale
    mov qword ptr [rbp+v1], 0
    mov edi, 32
    call vec_new
    mov r13, rax
    mov rbx, [rec_users+VEC_AT]
    mov r14, [rec_users+VEC_LEN]
1:  test r14, r14
    jz 3f
    cmp [rbx], r12
    jne 2f
    inv gv_number, [rbx+16], [rbx+24]
    movsd [rbp+v0], xmm0
    jmp 21f
2:  inv vec_push, r13
    movups xmm0, [rbx]
    movups [rax], xmm0
    movups xmm0, [rbx+16]
    movups [rax+16], xmm0
21: add rbx, 32
    dec r14
    jmp 1b
3:  movups xmm0, [r13]
    movups [rec_users], xmm0
    movups xmm0, [r13+16]
    movups [rec_users+16], xmm0
    call screens_read
    jno 8f
    mov rax, [rec_users+VEC_LEN]
    test rax, rax
    jz 5f
    # another application still wants its scale
    dec rax
    shl rax, 5
    add rax, [rec_users+VEC_AT]
    inv gv_number, [rax+16], [rax+24]
    movsd [rbp+v0], xmm0
    call all_at
    jyes 7f
    movsd xmm0, [rbp+v0]
    jmp 6f
5:  # If it is not what we made it, somebody has chosen another scale meanwhile, and that one stays.
    cmp qword ptr [rbp+v0], 0
    je 54f
    movsd xmm0, [rbp+v0]
    call all_at
    jno 54f
    xorpd xmm0, xmm0
    call all_at
    jyes 54f
    xorpd xmm0, xmm0
    call screens_apply
    jno 8f
54: inv vec_init, "offset rec_before", 32
    jmp 7f
6:  call screens_apply
    jno 8f
7:  call rec_save
    done
8:  call rec_close
9:  call sb_begin
    say_ "app-manager-asm-scale: the screen keeps its scale: "
    inv sb_str, [error], [error+8]
    mov dil, 10
    call sb_char
    call sb_peek
    mov rsi, rax
    inv write_all, 2
    done
