# The window at work: starting it, waiting for something to happen, and doing what that asks for.
.include "macros.inc"
.include "ui.inc"
.include "wl.inc"

.set PATIENCE, 120                  # milliseconds the first picture waits for the list of applications
.set TURN, 33                       # between two pictures of something that turns
.set LOOK_AFTER, 1200               # when it asks what is new
.set MOST_FDS, 40

.section .bss
.balign 8
began_at: .skip 8
turn_at: .skip 8                    # when what turns goes on
settle_look: .skip 8                # the desktop has changed something: when to look at it
watch: .skip 8                      # tells when the desktop's settings change
shown_once: .skip 8
.section .text
.balign 8

# What of the display server's the window makes use of
.section .rodata
.balign 8
app_wants:
    wanted "wl_compositor", 6, w_compositor, wl_nobody, comp_version
    wanted "wl_shm", 1, w_shm, wl_nobody
    wanted "xdg_wm_base", 5, w_base, base_says
    wanted "wl_seat", 8, w_seat, seat_says, seat_version
    wanted "wl_data_device_manager", 3, w_data, wl_nobody
    wanted "wp_viewporter", 1, w_views, wl_nobody
    wanted "wp_fractional_scale_manager_v1", 1, w_fractional, wl_nobody
    wanted "wp_cursor_shape_manager_v1", 1, w_shapes, wl_nobody
    wanted "xdg_activation_v1", 1, w_activation, wl_nobody
    .quad 0

# What has to be known before anything can be drawn
fn window_init
    inv checks_init, "offset checks"
    inv updates_load, "offset checks"
    call prefs_load
    call theme_read
    call palette
    call pictures_init
    inv fonts_load, [desk_font], [desk_font+8]
    jyes 9f
    lit rdi, rsi, "app-manager-asm: there is no TrueType font to write with\n"
    call die
9:  done
leaf scan_begin
    jmp rescan

# → eax: status to end with
fn run_window
    call ticks
    mov [began_at], rax
    call ignore_pipes
    # the longest work first, beside everything else
    call scan_begin
    call wl_connect
    jno 8f
    mov qword ptr [wl_wants], offset app_wants
    mov qword ptr [wl_screens], 1
    call wl_registry_get
    mov rdi, -1
    call wl_flush
    call window_init
    call wallpaper_look
    call scale_guess
    call wl_roundtrip
    cmp dword ptr [w_compositor], 0
    je 7f
    cmp dword ptr [w_base], 0
    je 7f
    cmp dword ptr [w_shm], 0
    je 7f
    call window_open
    call clip_begin
    call come_up
    call look_restart
    call refresh_scales
    mov rax, [began_at]
    add rax, LOOK_AFTER
    mov [updates_at], rax
    call watch_settings
1:  call turn_once
    cmp qword ptr [quit], 0
    je 1b
    call kill_tasks
    xor eax, eax
    done
7:  lit rdi, rsi, "app-manager-asm: this display server lacks something a window needs\n"
    call die
8:  lit rdi, rsi, "app-manager-asm: there is no Wayland display here\n"
    call die

# Once around: draws if need be, waits, and passes on what came
fn turn_once, MOST_FDS+2
    # the first picture is better a little later and complete
    cmp qword ptr [shown_once], 0
    jne 2f
    cmp qword ptr [apps], 0
    jne 1f
    call ticks
    sub rax, [began_at]
    cmp rax, PATIENCE
    jl 3f
1:  cmp qword ptr [configured], 0
    je 3f
    mov qword ptr [shown_once], 1
2:  call show_frame
    # letters came up that need another font
    cmp qword ptr [fonts_wanted], 0
    je 3f
    call fonts_more
    jz 3f
    call damage_all
3:  mov rdi, -1
    call wl_flush
    # what is waited for
    lea rbx, [rbp-48-(MOST_FDS+1)*8]
    mov eax, [wl_fd]
    mov [rbx], eax
    mov dword ptr [rbx+4], 1
    lea rdi, [rbx+8]
    cmp qword ptr [watch], 0
    je 31f
    mov eax, [watch]
    mov [rdi], eax
    mov dword ptr [rdi+4], 1
    add rdi, 8
31: cmp qword ptr [paste_fd], 0
    je 32f
    mov eax, [paste_fd]
    mov [rdi], eax
    mov dword ptr [rdi+4], 1
    add rdi, 8
32: call tasks_poll
    mov r12, rax
    sub r12, rbx
    shr r12, 3
    # and how long
    call how_long
    inv poll, rbx, r12, rax
    test rax, rax
    jle 9f
    # the display server first
    cmp word ptr [rbx+6], 0
    je 4f
    call wl_read
    jno 9f
4:  add rbx, 8
    dec r12
    jz 9f
    cmp word ptr [rbx+6], 0
    je 4b
    mov edi, [rbx]
    cmp [watch], rdi
    je 5f
    cmp [paste_fd], rdi
    je 6f
    # (what a task has to say may start and end others: the rest gets its turn the next time around)
    call task_event
    jmp 9f
5:  call settings_changed
    jmp 4b
6:  call paste_reads
    jmp 4b
9:  call reap
    call regions_free
    done

# Does what is due → rax: milliseconds until the next thing is, or -1
fn how_long
    call timers
    mov rbx, rax
    call ticks
    mov r12, rax
    # something turns
    cmp qword ptr [spins], 0
    je 2f
    cmp qword ptr [frame_out], 0
    jne 2f
    mov rax, [turn_at]
    cmp r12, rax
    jl 1f
    lea rax, [r12+TURN]
    mov [turn_at], rax
    mov edi, [spin_box]
    mov esi, [spin_box+4]
    mov edx, [spin_box+8]
    mov ecx, [spin_box+12]
    call damage
    jmp 7f
1:  call 8f
2:  # the words about a button
    mov rax, [tip_at]
    test rax, rax
    jz 3f
    cmp r12, rax
    jl 21f
    call show_tip
    jmp 7f
21: call 8f
3:  # a key that is held
    mov rax, [repeat_at]
    test rax, rax
    jz 4f
    cmp r12, rax
    jl 31f
    call key_again
    jmp 7f
31: call 8f
4:  mov rax, [settle_look]
    test rax, rax
    jz 5f
    cmp r12, rax
    jl 41f
    mov qword ptr [settle_look], 0
    call desk_changed
    jmp 7f
41: call 8f
5:  mov rax, [glass_due]
    test rax, rax
    jz 55f
    cmp r12, rax
    jl 51f
    call pane_keep
    jmp 55f
51: call 8f
55: # the first picture
    cmp qword ptr [shown_once], 0
    jne 6f
    mov rax, [began_at]
    add rax, PATIENCE
    cmp r12, rax
    jge 6f
    call 8f
6:  cmp qword ptr [dirty], 0
    je 61f
    cmp qword ptr [frame_out], 0
    jne 61f
    cmp qword ptr [shown_once], 0
    je 61f
    call buffer_free
    jyes 7f
61: mov rax, rbx
    done
7:  xor eax, eax                    # something is to be drawn
    done
8:  # rax: when: the earlier one counts
    sub rax, r12
    cmp rbx, -1
    je 81f
    cmp rax, rbx
    cmovl rbx, rax
    ret
81: mov rbx, rax
    ret

# ---- the desktop's settings ----
# They are all in one file, which is replaced when one changes
fn watch_settings
    mov edi, 0x80800
    sys 294                         # inotify_init1
    test rax, rax
    js 9f
    mov rbx, rax
    lit rdx, rcx, "dconf"
    inv join, [config], [config+8]
    inv cz, rax, rdx
    mov rdi, rbx
    mov rsi, rax
    mov edx, 0x88                   # moved to here, closed after writing
    sys 254                         # inotify_add_watch
    test rax, rax
    js 8f
    mov [watch], rbx
    done
8:  inv sys_close, rbx
9:  done
fn settings_changed, 64
    lea rsi, [rbp-48-63*8]
    mov edx, 512
    inv sys_read, [watch]
    # there may be several in a row
    call ticks
    add rax, 80
    mov [settle_look], rax
    done
fn desk_changed
    call theme_read
    inv fonts_load, [desk_font], [desk_font+8]
    mov edi, [screen_scale]
    call set_scale
    call look_changed
    done
# Another look was chosen, here or for the desktop
fn look_changed
    call palette
    call wallpaper_look
    call damage_all
    done
