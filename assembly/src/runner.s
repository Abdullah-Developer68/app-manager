# Starts one application at a display scale of its own, and stays in the background until it has closed.
#
#     app-manager-asm-scale PERCENT app|screen -- COMMAND…
#
# app: the application gets a display layer to itself (layer.s), a second Xwayland that shows its windows pixel by pixel.
# screen: the whole screen takes the scale until the application has closed (screenscale.s).
#
# Whatever goes wrong, the application still starts, only at the usual scale.
.include "macros.inc"

.section .bss
.balign 8
.globl r_words, r_vars, r_percent, r_display
r_words: .skip VEC_SIZE             # the command: places of its words, each with a zero at its end
r_vars: .skip VEC_SIZE              # the variables it gets
r_percent: .skip 8
r_signals: .skip 8                  # tells about the end of children, and when we are to end
r_display: .skip 16                 # the layer's name, such as `:3`
r_layer: .skip 8                    # its process

.section .rodata
r_launched: .asciz "GIO_LAUNCHED_DESKTOP_FILE"
r_wayland: .asciz "WAYLAND_DISPLAY"
r_shell: .asciz "/bin/sh"

.section .text.runner_start, "ax", @progbits
.globl runner_start
runner_start:
    mov rbx, rsp
    mov rax, [rbx]
    lea rax, [rbx+rax*8+16]
    mov [env_at], rax
    call heap_init
    call env_init
    mov rdi, [rbx]
    lea rsi, [rbx+8]
    call runner
    mov edi, eax
    call exit

# rdi: how many words, rsi: the words → eax: the status to end with
fn runner, 2
    mov r12, rdi
    mov r13, rsi
    cmp r12, 2
    jb 9f
    mov rdi, [r13+8]
    call len0
    if_is [r13+8], rax, "--layer", 8f
    cmp r12, 5
    jb 9f
    mov rdi, [r13+24]
    call len0
    if_is [r13+24], rax, "--", 1f
    jmp 9f
1:  mov rdi, [r13+8]
    call len0
    mov rsi, rax
    mov rdi, [r13+8]
    call parse_num
    jno 9f
    cmp rax, 100
    jb 9f
    cmp rax, 400
    ja 9f
    mov [r_percent], rax
    mov rdi, [r13+16]
    call len0
    mov r14, rax
    xor ebx, ebx
    if_is [r13+16], r14, "app", 2f
    inc ebx
    if_is [r13+16], r14, "screen", 2f
    jmp 9f
2:  # the command
    inv vec_init, "offset r_words", 8
    lea r13, [r13+32]
3:  mov rsi, [r13]
    test rsi, rsi
    jz 4f
    inv vec_push_q, "offset r_words"
    add r13, 8
    jmp 3b
4:  call follow_update
    mov rax, [r_words+VEC_AT]
    mov rdi, [rax]
    call len0
    mov rsi, rax
    mov rax, [r_words+VEC_AT]
    mov rdi, [rax]
    call find_program
    test rax, rax
    jz 7f
    test ebx, ebx
    jnz 5f
    call run_alone
    jmp 6f
5:  call run_with_screen
6:  # eax: its status, or -1 when it was not started
    cmp eax, -1
    jne 99f
    call sb_begin
    say_ "app-manager-asm-scale: "
    inv sb_str, [error], [error+8]
    mov dil, 10
    call sb_char
    call sb_peek
    mov rsi, rax
    inv write_all, 2
    lit rdi, rsi, "Could not set the display scale"
    lit rdx, rcx, "The app starts at the usual scale instead."
    call notice_show
7:  call run_plainly
99: done
8:  lea rdi, [r13+16]
    call layer_run
    xor eax, eax
    done
9:  lit rsi, rdx, "Usage: app-manager-asm-scale PERCENT app|screen -- COMMAND…\nStarts COMMAND at a display scale of its own.\n"
    inv write_all, 2
    mov eax, 2
    done

# A zero belongs behind the last word
fn words_end
    inv vec_push_q, "offset r_words", 0
    dec qword ptr [r_words+VEC_LEN]
    done

# Becomes the application, which then runs as if we had never been there. Comes back only when it could not be started → eax: 127
fn run_plainly
    call words_end
    inv exec, [r_words+VEC_AT], [env_at]
    mov rax, [r_words+VEC_AT]
    mov rbx, [rax]
    mov rdi, rbx
    call len0
    mov r12, rax
    call sb_begin
    inv sb_str, rbx, r12
    say_ ": could not be started\n"
    call sb_peek
    mov rsi, rax
    inv write_all, 2
    mov eax, 127
    done

# rdi, rsi: the name of a program → rax, rdx: its file, or 0
.globl find_program
fn find_program, 4
    mov r12, rdi
    mov r13, rsi
    inv find_byte, r12, r13, '/'
    cmp rax, -1
    je 1f
    inv exists, r12, r13
    jno 9f
    mov rax, r12
    mov rdx, r13
    test rax, rax
    done
1:  mov edi, offset r_path
    call getenv
    test rax, rax
    jz 9f
    lea rdi, [rbp+v3]
    mov rsi, rax
    call cursor_init
2:  lea rdi, [rbp+v3]
    mov dl, ':'
    call next_part
    jno 9f
    inv join, rax, rdx, r12, r13
    mov rbx, rax
    mov r14, rdx
    inv is_file, rbx, r14
    jno 2b
    mov rax, rbx
    mov rdx, r14
    test rax, rax
    done
9:  no
.section .rodata
r_path: .asciz "PATH"

# An update may have changed how the application starts. The launcher is brought in line for the next time; if its program has moved away
# already, its new command is the one to use now.
fn follow_update
    mov edi, offset r_launched
    call getenv
    test rax, rax
    jz 9f
    mov r12, rax
    mov r13, rdx
    xor edi, edi
    call launchers_locale
    inv refresh_one, r12, r13
    jno 9f
    mov rax, [r_words+VEC_AT]
    mov rbx, [rax]
    mov rdi, rbx
    call len0
    inv find_program, rbx, rax
    test rax, rax
    jnz 9f
    inv read_launcher, r12, r13
    test rax, rax
    jz 9f
    mov r14, [rax+LAU_EXEC+VEC_LEN]
    mov rbx, [rax+LAU_EXEC+VEC_AT]
    test r14, r14
    jz 9f
    inv vec_init, "offset r_words", 8
1:  inv dup, [rbx], [rbx+8]
    inv vec_push_q, "offset r_words", rax
    add rbx, 16
    dec r14
    jnz 1b
9:  done

# ---- in a layer of its own, or with the whole screen ----
# → eax: the status of the application, or -1 with an `error`
fn run_alone, 2
    call family_begin
    # In an X11 session the layer has nothing to be shown on.
    mov edi, offset r_wayland
    call getenv
    test rax, rax
    jz 5f
    test rdx, rdx
    jz 5f
    # Is it the scale the application would have anyway? Then nothing is needed.
    call screens_read
    mov qword ptr [rbp+v0], 0       # the smallest scale of a screen, as text
    mov qword ptr [rbp+v1], 0
    jno 4f
    mov rbx, [g_areas]
    mov r12, [rbx+GV_ITEMS+VEC_LEN]
    mov rbx, [rbx+GV_ITEMS+VEC_AT]
    test r12, r12
    jz 4f
    mov r13d, 1                     # all are the same as ours
1:  mov rax, [rbx]
    inv gv_item, rax, 2
    mov r14, rax
    movsd xmm0, [r14+GV_NUM]
    cvtsi2sd xmm1, qword ptr [r_percent]
    divsd xmm1, [hundred]
    subsd xmm1, xmm0
    andpd xmm1, [no_sign]
    comisd xmm1, [cent]
    jb 2f
    xor r13d, r13d
2:  mov rax, [rbp+v0]
    test rax, rax
    jz 3f
    movsd xmm1, [rax+GV_NUM]
    comisd xmm0, xmm1
    jae 31f
3:  mov [rbp+v0], r14
31: add rbx, 8
    dec r12
    jnz 1b
    test r13d, r13d
    jnz 5f
4:  inv layer_start, [rbp+v0]
    cmp qword ptr [r_display], 0
    je 6f
    call start_inside
    inv family_live, 1
    mov ebx, eax
    call layer_stop
    mov eax, ebx
    done
5:  call family_leave
    call run_plainly
    done
6:  call layer_stop
    lit rax, rdx, "The display layer did not start. Is Xwayland installed?"
    ststr error, rax, rdx
7:  call family_leave
    mov eax, -1
    done
.section .rodata
.balign 16
.globl no_sign
no_sign: .quad 0x7fffffffffffffff, 0
.globl hundred
hundred: .double 100
cent: .double 0.01

fn run_with_screen
    call family_begin
    call screen_change
    jno 9f
    mov rax, [env_at]
    mov [r_vars+VEC_AT], rax
    inv family_live, 0
    mov ebx, eax
    call screen_undo
    mov eax, ebx
    done
9:  call family_leave
    mov eax, -1
    done

# ---- the application and everything it starts ----
# Many launchers are scripts that start the real program and end at once, so we wait for all of it.
.set CHECK_EVERY, 10000             # how often to look whether helpers in the background still matter,
.set PATIENCE, 60000                # and how long they may not before we stop waiting. (A launcher that closes a moment before its game
                                    # opens is not the end.)
.set WATCHED, 0x14003               # the signals 1, 2, 15 and 17

# To be called first of all: a program started already could end unnoticed.
fn family_begin, 1
    # programs whose parent has ended become our children instead of the session's
    mov edi, 36                     # PR_SET_CHILD_SUBREAPER
    mov esi, 1
    sys 157
    xor edi, edi                    # block
    call watched_signals
    mov qword ptr [rbp+v0], WATCHED
    mov edi, -1
    lea rsi, [rbp+v0]
    mov edx, 8
    mov r10d, 0x80800               # not kept by programs, does not wait
    sys 289                         # signalfd4
    mov [r_signals], rax
    done
# edi: 0 to keep them to ourselves, 1 to have them as usual
leaf watched_signals
    push WATCHED
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    sys 14                          # rt_sigprocmask
    pop rax
    ret
# This program may be about to become the application.
leaf family_leave
    mov edi, 36
    xor esi, esi
    sys 157
    mov rdi, [r_signals]
    call sys_close
    mov edi, 1
    jmp watched_signals

# Starts r_words with r_vars and waits until all of it has ended, or until only helpers are left which have not mattered for a while.
# rdi: 1 when it is in the layer: helpers matter as long as they use it → eax: its status, or -1 when it could not be started
fn family_live, 6
    .set l_layered, v0
    .set l_ended, v1                # the command itself has
    .set l_status, v2
    .set l_idle, v3                 # since when nothing matters, or 0
    .set l_pipe, v4
    mov [rbp+l_layered], rdi
    mov qword ptr [rbp+l_ended], 0
    call words_end
    mov qword ptr [rbp+l_idle], 0
    # the pipe tells whether it became the program: then it closes without a word
    lea rdi, [rbp+l_pipe]
    mov esi, 0x80000
    call pipe2
    call fork
    test eax, eax
    jnz 1f
    mov edi, 1
    call watched_signals
    inv exec, [r_words+VEC_AT], [r_vars+VEC_AT]
    mov edi, [rbp+l_pipe+4]
    mov esi, offset r_shell
    mov edx, 1
    call sys_write
    mov edi, 127
    call exit
1:  mov r12, rax
    mov edi, [rbp+l_pipe+4]
    call sys_close
2:  mov edi, [rbp+l_pipe]
    lea rsi, [rbp+v5]
    mov edx, 1
    call sys_read
    cmp rax, -4
    je 2b
    mov rbx, rax
    mov edi, [rbp+l_pipe]
    call sys_close
    test rbx, rbx
    jle 3f
    inv wait_for, r12
    lit rax, rdx, "The program could not be started"
    ststr error, rax, rdx
    mov eax, -1
    done
3:  # collect everybody who has ended; the layer is left to its owner
    inv collect_children, r12
    mov r13, rax                    # is anybody left
    cmp rdx, -1
    je 4f
    mov [rbp+l_status], rdx
    mov qword ptr [rbp+l_ended], 1
4:  cmp qword ptr [rbp+l_ended], 0
    je 7f
    test r13, r13
    jz 9f
    cmp qword ptr [rbp+l_layered], 0
    je 5f
    call layer_in_use
    jno 6f
5:  mov qword ptr [rbp+l_idle], 0
    jmp 7f
6:  call ticks
    cmp qword ptr [rbp+l_idle], 0
    jne 61f
    mov [rbp+l_idle], rax
61: sub rax, [rbp+l_idle]
    cmp rax, PATIENCE
    ja 9f
7:  # while the command itself runs, nothing wakes us up but its end
    mov rdi, -1
    mov eax, CHECK_EVERY
    cmp qword ptr [rbp+l_ended], 0
    cmovne rdi, rax
    call next_signal
    test eax, eax
    jz 3b
    cmp eax, 17
    je 3b
    mov ebx, eax
    cmp qword ptr [rbp+l_ended], 0
    jne 8f
    inv kill, r12, rbx
8:  lea eax, [rbx+128]
    done
9:  # as it ended, or 1 when a signal ended it
    mov rax, [rbp+l_status]
    cmp rax, 256
    jb 91f
    mov eax, 1
91: done

# rdi: milliseconds or -1 → eax: a signal, or 0
fn next_signal, 18
    mov rdx, rdi
    mov eax, [r_signals]
    mov [rbp+v0], eax
    mov dword ptr [rbp+v0+4], 1
    lea rdi, [rbp+v0]
    mov esi, 1
    call poll
    cmp eax, 1
    jne 9f
    mov rdi, [r_signals]
    lea rsi, [rbp+v17]
    mov edx, 128
    call sys_read
    cmp rax, 128
    jne 9f
    mov eax, [rbp+v17]
    done
9:  xor eax, eax
    done

# rdi: the command → rax: whether any child is left besides the layer, rdx: the status of the command if it has ended, or -1
fn collect_children, 8
    .set y_main, v0
    .set y_left, v1
    .set y_status, v2
    mov [rbp+y_main], rdi
    mov qword ptr [rbp+y_left], 0
    mov qword ptr [rbp+y_status], -1
    call heap_mark
    mov r15, rax
    call getpid
    mov rbx, rax
    call sb_begin
    say_ "/proc/self/task/"
    inv sb_num, rbx
    say_ "/children"
    call sb_end
    inv read_file, rax, rdx
    test rax, rax
    jz 9f
    lea rdi, [rbp+v5]
    mov rsi, rax
    call cursor_init
1:  lea rdi, [rbp+v5]
    call next_word
    jno 9f
    inv parse_num, rax, rdx
    jno 1b
    mov r12, rax
    cmp r12, [r_layer]
    je 1b
    mov rdi, r12
    lea rsi, [rbp+v6]
    mov edx, 1                      # does not wait
    xor r10d, r10d
    sys 61
    cmp eax, r12d
    je 2f
    mov qword ptr [rbp+y_left], 1
    jmp 1b
2:  cmp r12, [rbp+y_main]
    jne 1b
    mov eax, [rbp+v6]
    mov ecx, eax
    and ecx, 0x7f
    jz 3f
    lea eax, [rcx+256]
    jmp 4f
3:  shr eax, 8
    and eax, 0xff
4:  mov [rbp+y_status], rax
    jmp 1b
9:  inv heap_release, r15
    mov rax, [rbp+y_left]
    mov rdx, [rbp+y_status]
    done

# ---- the layer, seen from outside ----
# rdi: the scale of the screen (see gvariant.s), or 0. Starts the layer and waits until programs can open windows on it: r_display.
fn layer_start, 2
    mov r12, rdi
    lea rdi, [rbp+v0]
    mov esi, 0x80000
    call pipe2
    call sb_begin
    inv sb_num, [r_percent]
    call sb_end
    mov rbx, rax
    call argv_begin
    arg_lit "/proc/self/exe"
    arg_lit "--layer"
    mov rdi, rbx
    call len0
    inv argv_add, rbx, rax
    test r12, r12
    jz 1f
    inv argv_add, [r12+GV_TEXT], [r12+GV_TEXT+8]
1:  call argv_end
    mov r13, rax
    call getpid
    mov r14, rax
    call fork
    test eax, eax
    jnz 2f
    # It must not outlive the one who started it.
    mov edi, 1                      # PR_SET_PDEATHSIG
    mov esi, 15
    sys 157
    sys 110                         # getppid
    cmp rax, r14
    jne 11f
    mov edi, 1
    call watched_signals
    mov edi, [rbp+v0+4]
    mov esi, 1
    sys 33
    lit rdi, rsi, "/dev/null"
    xor edx, edx
    xor ecx, ecx
    call sys_open
    mov rdi, rax
    xor esi, esi
    sys 33
    inv exec, r13, [env_at]
11: mov edi, 127
    call exit
2:  mov [r_layer], rax
    mov edi, [rbp+v0+4]
    call sys_close
    mov eax, [rbp+v0]
    mov [rbp+v1], eax
    mov dword ptr [rbp+v1+4], 1
3:  lea rdi, [rbp+v1]
    mov esi, 1
    mov edx, 15000
    call poll
    cmp rax, -4
    je 3b
    cmp eax, 1
    jne 9f
    mov edi, 64
    call alloc
    mov rbx, rax
    mov edi, [rbp+v0]
    mov rsi, rbx
    mov edx, 60
    call sys_read
    jle 9f
    inv trim, rbx, rax
    test rdx, rdx
    jz 9f
    inv dup, rax, rdx
    ststr r_display, rax, rdx
9:  mov edi, [rbp+v0]
    call sys_close
    done

leaf layer_stop
    cmp qword ptr [r_layer], 0
    je 1f
    inv kill, [r_layer], 9
    mov rdi, [r_layer]
    mov qword ptr [r_layer], 0
    jmp wait_for
1:  ret

# → yes if any program is connected to the layer
fn layer_in_use, 4
    call heap_mark
    mov r15, rax
    xor r14d, r14d
    call sb_begin
    say_ "/tmp/.X11-unix/X"
    mov rdi, [r_display]
    mov rsi, [r_display+8]
    inc rdi
    dec rsi
    call sb_str
    call sb_end
    mov r12, rax
    mov r13, rdx
    lit rdi, rsi, "/proc/net/unix"
    call read_file
    test rax, rax
    jz 9f
    lea rdi, [rbp+v3]
    mov rsi, rax
    call cursor_init
1:  lea rdi, [rbp+v3]
    call next_line
    jno 9f
    # Num RefCount Protocol Flags Type St Inode Path, where St is 03 for an open connection
    cmp rdx, r13
    jb 1b
    lea rbx, [rax+rdx]
    sub rbx, r13
    cmp byte ptr [rbx-1], 32
    je 2f
    cmp byte ptr [rbx-1], '@'
    jne 1b
2:  push rax
    push rdx
    inv str_eq, rbx, r13, r12, r13
    pop rsi
    pop rdi
    jno 1b
    lit rdx, rcx, " 03 "
    call str_has
    jno 1b
    inc r14d
9:  inv heap_release, r15
    test r14d, r14d
    done
