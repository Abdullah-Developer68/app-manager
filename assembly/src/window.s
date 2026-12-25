# The window: its frame, the bar at the top, the sidebar, the toolbar and the status line, and which page is between them.
.include "macros.inc"
.include "ui.inc"

.section .bss
.balign 16
.globl win_w, win_h, win_margin, win_corner, win_max, on_settings, sel_key, loading, first_scan, asking, scroll, scroll_max, notices, notice_count, dialog_open, in_x, in_y, in_w, in_h, page
win_w: .skip 4                      # all of it, with the margin its shadow is in; units
win_h: .skip 4
win_margin: .skip 4
win_corner: .skip 4
win_max: .skip 8                    # it is as large as the screen
in_x: .skip 4                       # the window without that margin
in_y: .skip 4
in_w: .skip 4
in_h: .skip 4
page: .skip 16                      # where the page is: x, y, w, h
on_settings: .skip 8
sel_key: .skip 16                   # the application that is selected
loading: .skip 8                    # the applications are being looked for
asking: .skip 8*3                   # sources being asked what is new: 0 no, 1 yes, 2 and again after that, 3 with new package lists
scroll: .skip 8                     # how far down the list is, in units
scroll_max: .skip 8
notices: .skip NOTICES*N_BYTES
notice_count: .skip 8
dialog_open: .skip 8
wide: .skip 8                       # there is room for one more column
roomy: .skip 8                      # and for the details

.section .rodata
.balign 4
source_icons: .long I_PACKAGE, I_LAYERS, I_DIAMONDS, I_WINDOW, I_FOLDER
.globl source_icons, wide, roomy
.balign 8

# Draws everything that is inside of `clip` into `fb`
fn draw_window, 8
    mov qword ptr [zone_count], 0
    mov qword ptr [spins], 0
    mov dword ptr [opacity], 255
    mov dword ptr [dry], 0
    mov dword ptr [view], 0
    mov dword ptr [view+4], 0
    mov eax, [fb_w]
    mov [view+8], eax
    mov eax, [fb_h]
    mov [view+12], eax
    line_height 19*U
    mov eax, [win_margin]
    mov [in_x], eax
    mov [in_y], eax
    add eax, eax
    mov ecx, [win_w]
    sub ecx, eax
    mov [in_w], ecx
    mov ecx, [win_h]
    sub ecx, eax
    mov [in_h], ecx
    xor eax, eax
    cmp dword ptr [win_w], 860*U
    setg al
    mov [wide], rax
    xor eax, eax
    cmp dword ptr [in_w], 940*U
    setg al
    mov [roomy], rax
    call draw_ground
    call top_bar
    call sidebar
    # the panel
    mov eax, [in_w]
    sub eax, SIDEBAR+10*U
    mov ecx, [in_h]
    sub ecx, TOP_BAR+10*U
    mov r12d, eax
    mov r13d, ecx
    mov r14d, [in_x]
    add r14d, SIDEBAR
    mov r15d, [in_y]
    add r15d, TOP_BAR
    at r14d, r15d, r12d, r13d
    fill P_CONTENT, PANEL_RADIUS
    edge P_BORDER, PANEL_RADIUS
    # what it holds is inside of its edge
    add r14d, U
    add r15d, U
    sub r12d, 2*U
    sub r13d, 2*U
    mov eax, [toolbar_h]
    at r14d, r15d, r12d, eax
    call toolbar
    call works_running
    mov rbx, rax
    cmp qword ptr [on_settings], 0
    je 1f
    test rbx, rbx
    jz 2f
1:  lea eax, [r15+r13-32*U]
    at r14d, eax, r12d, 32*U
    call status_line
    sub r13d, 32*U
2:  add r15d, [toolbar_h]
    sub r13d, [toolbar_h]
    # the details stand beside the page
    cmp dword ptr [pref_details], 0
    je 3f
    cmp qword ptr [on_settings], 0
    jne 3f
    cmp qword ptr [roomy], 0
    je 3f
    lea eax, [r14+r12-DETAILS]
    at eax, r15d, DETAILS, r13d
    call details
    sub r12d, DETAILS
3:  mov [page], r14d
    mov [page+4], r15d
    mov [page+8], r12d
    mov [page+12], r13d
    take_box page
    cmp qword ptr [on_settings], 0
    jne 4f
    call list_page
    jmp 5f
4:  call settings_page
5:  call draw_notices
    cmp qword ptr [dialog_open], 0
    je 6f
    call draw_dialog
6:  # one hairline over everything, so that nothing swallows the edge of the window
    mov eax, [in_x]
    mov ecx, [in_y]
    mov edx, [in_w]
    mov esi, [in_h]
    at eax, ecx, edx, esi
    mov edi, [pal+P_BORDER]
    mov esi, [win_corner]
    call box_edge
    call draw_tip
    done

# The bar at the top: the window is moved by it
fn top_bar, 4
    mov eax, [in_x]
    mov ecx, [in_y]
    mov edx, [in_w]
    at eax, ecx, edx, TOP_BAR
    xor edi, edi
    mov edi, offset do_nothing
    xor esi, esi
    mov edx, Z_BAR
    xor ecx, ecx
    xor r8d, r8d
    call zone
    mov r12d, [in_x]
    add r12d, 16*U
    mov r13d, [in_y]
    mov edi, [buttons_left]
    mov esi, r12d
    call window_buttons
    lea r12d, [r12+rax+10*U]
    lea esi, [r12]
    lea edx, [r13+17*U]
    call logo
    style 13*U, SEMIBOLD, P_TEXT
    add r12d, 32*U
    lea eax, [r13+18*U+U/2]
    put_lit r12d, eax, "App Manager"
    # the field for searching, as wide as the buttons of the window leave it
    mov edi, [buttons_right]
    call buttons_wide
    mov r14d, eax
    mov eax, [in_x]
    add eax, SIDEBAR
    lea ecx, [r13+10*U]
    mov edx, [in_w]
    sub edx, SIDEBAR+22*U
    sub edx, r14d
    at eax, ecx, edx, 36*U
    call search_field
    # and these
    mov esi, [in_x]
    add esi, [in_w]
    sub esi, 10*U
    sub esi, r14d
    mov edi, [buttons_right]
    call window_buttons
    done
.globl do_nothing
leaf do_nothing
    ret

# edi: which (a byte each) → eax: how wide they are
leaf buttons_wide
    xor eax, eax
    test edi, edi
    jz 9f
    mov eax, 32*U
    shr edi, 8
    jz 9f
    mov eax, 66*U
    shr edi, 8
    jz 9f
    mov eax, 100*U
9:  ret
# edi: which, esi: x → eax: how wide they are together
fn window_buttons, 4
    mov ebx, edi
    mov r12d, esi
    mov r13d, esi
1:  movzx r14d, bl
    test r14d, r14d
    jz 9f
    shr ebx, 8
    mov eax, [in_y]
    add eax, 12*U
    at r12d, eax, 32*U, 32*U
    cmp r14d, 2
    je 2f
    ja 3f
    lit rcx, r8, "Minimize"
    mov edi, offset do_minimize
    mov edx, I_MINUS
    jmp 4f
2:  lit rcx, r8, "Maximize"
    mov edi, offset do_maximize
    mov edx, I_SQUARE
    cmp qword ptr [win_max], 0
    je 4f
    lit rcx, r8, "Restore"
    mov edx, I_RESTORE
    jmp 4f
3:  lit rcx, r8, "Close"
    mov edi, offset do_close
    mov edx, I_X
4:  xor esi, esi
    mov r9d, 16*U
    call icon_button
    add r12d, 34*U
    jmp 1b
9:  mov eax, r12d
    sub eax, r13d
    jz 91f
    sub eax, 2*U
91: done

# ---- the sidebar ----
fn sidebar, 4
    # (a place without anything to click: the wheel does nothing here)
    mov r12d, [in_x]
    add r12d, 10*U
    mov r13d, [in_y]
    add r13d, TOP_BAR
    xor ebx, ebx
1:  cmp ebx, F_COUNT
    jae 5f
    # a title before some
    lit rdi, rsi, "Installed from"
    cmp ebx, F_FROM
    je 2f
    lit rdi, rsi, "Without a window"
    cmp ebx, F_CLI
    je 2f
    lit rdi, rsi, "On screen"
    cmp ebx, F_SCALED
    jne 3f
2:  mov r14, rdi
    mov r15, rsi
    style 11*U, SEMIBOLD, P_TEXT3
    lea edx, [r12+11*U]
    lea ecx, [r13+14*U]
    inv put, r14, r15
    add r13d, 39*U
3:  mov eax, [nav_h]
    at r12d, r13d, SIDEBAR-20*U, eax
    mov edi, offset do_filter
    mov esi, ebx
    movzx edx, byte ptr [filter_icons+rbx]
    mov eax, ebx
    shl eax, 4
    mov rcx, [filter_titles+rax]
    mov r8, [filter_titles+rax+8]
    xor r9d, r9d
    cmp [filter], rbx
    jne 4f
    cmp qword ptr [on_settings], 0
    jne 4f
    inc r9d
4:  call side_item
    # how many there are, once that is known
    call first_look
    jnz 45f
    cmp ebx, F_UPDATES
    jne 41f
    cmp qword ptr [checks+CHK_KNOWN], 0
    jne 42f
    cmp qword ptr [checks+CHK_BYTES+CHK_KNOWN], 0
    jne 42f
    cmp qword ptr [checks+2*CHK_BYTES+CHK_KNOWN], 0
    je 45f
42: call offers_count
    jmp 43f
41: mov edi, ebx
    call filter_count
43: mov r14, rax
    style 12*U, REGULAR, P_TEXT3
    call sb_begin
    inv sb_num, r14
    call sb_peek
    mov rdi, rax
    mov rsi, rdx
    lea edx, [r12+SIDEBAR-31*U]
    lea ecx, [r13+7*U+U/2]
    call put_right
45: add r13d, [nav_step]
    inc ebx
    jmp 1b
5:  # at the lower end
    mov r13d, [in_y]
    add r13d, [in_h]
    sub r13d, 53*U
    lea eax, [r12+2*U]
    at eax, r13d, SIDEBAR-24*U, U
    fill P_DIVIDER
    add r13d, 9*U
    at r12d, r13d, SIDEBAR-20*U, 34*U
    mov edi, offset do_settings
    xor esi, esi
    mov edx, I_SETTINGS
    lit rcx, r8, "Settings"
    mov r9d, [on_settings]
    call side_item
    done
.section .rodata
filter_icons: .byte I_GRID, I_UPDATE, I_PACKAGE, I_LAYERS, I_DIAMONDS, I_WINDOW, I_FOLDER, I_TERMINAL, I_SCALING
# In the box. rdi, rsi: what a click does, edx: icon, rcx, r8: words, r9d: whether it is the one that is shown
fn side_item, 2
    mov r12d, edx
    mov r13, rcx
    mov r14, r8
    mov r15d, r9d
    mov edx, Z_TAB|C_HAND<<8
    xor ecx, ecx
    xor r8d, r8d
    call zone
    mov ebx, eax
    test ebx, FOCUSED
    jz 1f
    mov esi, 10*U
    call box_ring
1:  test r15d, r15d
    jz 2f
    mov esi, 10*U
    call glass_pill
    jmp 3f
2:  test ebx, HOT
    jz 3f
    fill P_HOVER, 10*U
3:  mov edi, r12d
    mov esi, [bx_x]
    add esi, 11*U
    mov edx, [bx_y]
    add edx, 9*U
    mov ecx, 16*U
    mov r8d, [pal+P_ACCENT]
    call icon
    style 13*U, REGULAR, P_TEXT
    mov edx, [bx_x]
    add edx, 37*U
    mov ecx, [bx_y]
    add ecx, 7*U+U/2
    inv put, r13, r14
    done

# Nothing is known yet: numbers would all be zero. → yes if so
leaf first_look
    xor eax, eax
    cmp qword ptr [apps], 0
    sete al
    test eax, eax
    ret

# ---- the toolbar ----
fn toolbar, 4
    keep_box rbp+v1
    mov r12d, [bx_x]
    add r12d, [bx_w]
    sub r12d, 8*U                   # where the next thing ends
    mov r13d, [bx_y]
    # its lower edge
    mov eax, [bx_x]
    mov ecx, [toolbar_h]
    lea ecx, [r13+rcx-U]
    mov edx, [bx_w]
    at eax, ecx, edx, U
    fill P_DIVIDER
    style 15*U, SEMIBOLD, P_TEXT
    mov edx, [rbp+v1]
    add edx, 18*U
    lea ecx, [r13+13*U]
    cmp qword ptr [on_settings], 0
    jne 8f
    mov rax, [filter]
    shl eax, 4
    inv put, [filter_titles+rax], [filter_titles+rax+8]
    # the details can be put away
    cmp qword ptr [roomy], 0
    je 2f
    sub r12d, 32*U
    lea eax, [r13+6*U+U/2]
    at r12d, eax, 32*U, 32*U
    lit rcx, r8, "Show details"
    cmp dword ptr [pref_details], 0
    je 1f
    fill P_PRESSED, RADIUS
    lit rcx, r8, "Hide details"
1:  mov edi, offset do_details
    xor esi, esi
    mov edx, I_PANEL
    mov r9d, 16*U
    call icon_button
    sub r12d, 4*U
2:  sub r12d, 32*U
    lea eax, [r13+6*U+U/2]
    at r12d, eax, 32*U, 32*U
    mov rax, [loading]
    lit rcx, r8, "Look again (F5)"
    cmp qword ptr [filter], F_UPDATES
    jne 3f
    call asking_any
    lit rcx, r8, "Look for updates (F5)"
3:  test rax, rax
    jz 4f
    lea esi, [r12+8*U]
    mov edx, [bx_y]
    add edx, 8*U
    mov ecx, 16*U
    mov r8d, [pal+P_TEXT2]
    call spinner
    jmp 5f
4:  mov edi, offset do_refresh
    xor esi, esi
    mov edx, I_REFRESH
    mov r9d, 16*U
    call icon_button
5:  cmp qword ptr [filter], F_UPDATES
    jne 9f
    # all updates there are
    mov r14d, ACCENT
    mov edi, W_ALL
    call work_of_kind
    test rax, rax
    lit rdi, rsi, "Update everything"
    jz 6f
    lit rdi, rsi, "Updating…"
    or r14d, OFF
    jmp 7f
6:  push rdi
    push rsi
    call offers_count
    pop rsi
    pop rdi
    test rax, rax
    jnz 7f
    or r14d, OFF
7:  mov rbx, rdi
    mov r15, rsi
    mov dword ptr [ts_size], 13*U
    call button_width
    sub eax, 4*U
    sub r12d, 10*U
    sub r12d, eax
    lea ecx, [r13+7*U+U/2]
    at r12d, ecx, eax, 30*U
    mov ecx, offset do_update_all
    xor r8d, r8d
    inv button, rbx, r15, r14
    jmp 9f
8:  lit rdi, rsi, "Settings"
    call put
9:  done
# → rax: not 0 when some source is being asked what is new
leaf asking_any
    mov rax, [asking]
    or rax, [asking+8]
    or rax, [asking+16]
    ret

# ---- the line at the bottom ----
fn status_line, 8
    keep_box rbp+v1
    mov r12d, [bx_x]
    mov r13d, [bx_y]
    mov eax, [bx_w]
    at r12d, r13d, eax, U
    fill P_DIVIDER
    add r13d, 7*U                   # the text
    add r12d, 18*U
    mov r14d, [rbp+v1]
    add r14d, [rbp+v1+8]
    sub r14d, 18*U                  # what is right of here is taken
    style 12*U, REGULAR, P_TEXT2
    # the job that is under way, on the right
    call works_running
    mov rbx, rax
    test rax, rax
    jz 4f
    call works_waiting
    test rax, rax
    jz 1f
    call sb_begin
    inv sb_num, rax
    say_ " more"
    call sb_peek
    mov rdi, rax
    mov rsi, rdx
    mov edx, r14d
    mov ecx, r13d
    call put_right
    sub r14d, eax
    sub r14d, 10*U
1:  # it can be broken off
    mov rdi, rbx
    call work_can_stop
    jz 2f
    sub r14d, 24*U
    lea eax, [r13-3*U]
    at r14d, eax, 24*U, 24*U
    mov edi, offset do_stop
    mov rsi, rbx
    mov edx, I_X
    lit rcx, r8, "Stop"
    mov r9d, 16*U
    call icon_button
    sub r14d, 10*U
2:  mov rdi, rbx
    call work_percent               # in tenths, below 0 when it is not known
    test rax, rax
    js 3f
    mov r15, rax
    call sb_begin
    lea rax, [r15+5]
    xor edx, edx
    mov ecx, 10
    div rcx
    inv sb_num, rax
    say_ " %"
    call sb_peek
    mov rdi, rax
    mov rsi, rdx
    mov edx, r14d
    mov ecx, r13d
    call put_right
    sub r14d, eax
    sub r14d, 130*U
    lea ecx, [r13+7*U+U/2]
    at r14d, ecx, 120*U, 4*U
    mov edi, r15d
    mov esi, [pal+P_ACCENT]
    call bar
    sub r14d, 10*U
3:  mov rdi, rbx
    call work_step
    mov rdi, rax
    mov rsi, rdx
    style 12*U, REGULAR, P_TEXT
    mov edx, r14d
    mov ecx, r13d
    call put_right
    sub r14d, eax
    sub r14d, 12*U
4:  cmp qword ptr [on_settings], 0
    jne 9f
    call first_look
    jnz 9f
    # from when on a new scale counts
    cmp qword ptr [filter], F_SCALED
    jne 5f
    cmp qword ptr [row_count], 0
    je 5f
    style 12*U, REGULAR, P_TEXT2
    call when_it_counts
    mov r15, rax
    mov rbx, rdx
    inv text_width, r15, rbx
    sub r14d, eax
    mov edx, r14d
    mov ecx, r13d
    inv put, r15, rbx
    sub r14d, 22*U
    lea edx, [r13+2*U]
    mov edi, r14d
    mov esi, edx
    call counts_icon
    sub r14d, 12*U
5:  # what is on the page, in short
    style 12*U, REGULAR, P_TEXT2
    call sb_begin
    cmp qword ptr [filter], F_UPDATES
    jne 6f
    call updates_in_short
    jmp 8f
6:  inv sb_num, [row_count]
    say_ " app"
    cmp qword ptr [row_count], 1
    je 7f
    mov dil, 's'
    call sb_char
7:  say_ " · "
    xor r15d, r15d
    xor ecx, ecx
71: cmp rcx, [row_count]
    jae 72f
    mov rax, [rows+rcx*8]
    mov rax, [rax+APP_SIZE]
    inc rcx
    test rax, rax
    js 71b
    add r15, rax
    jmp 71b
72: inv sb_size, r15
8:  call sb_peek
    mov rdi, rax
    mov rsi, rdx
    mov edx, r12d
    mov ecx, r13d
    mov r8d, r14d
    sub r8d, r12d
    call put_cut
9:  done

# ---- the program's own picture, 22 by 22. esi: x, edx: y ----
fn logo, 8
    mov eax, esi
    call dev
    mov r12d, eax
    mov eax, edx
    call dev
    mov r13d, eax
    mov eax, 22*U
    call dev
    mov r14d, eax                   # pixels
    mov edi, r12d
    mov esi, r13d
    lea edx, [r12+r14]
    lea ecx, [r13+r14]
    call in_clip
    jno 9f
    cmp [logo_size], r14d
    je 1f
    mov [logo_size], r14d
    mov edi, offset logo_picture
    mov esi, r14d
    call draw_logo
1:  mov edi, offset logo_picture
    mov esi, r14d
    mov edx, r14d
    mov ecx, r12d
    mov r8d, r13d
    call blit
9:  done
.section .bss
.balign 16
logo_picture: .skip 128*128*4
logo_size: .skip 4

# rdi: where to, esi: how many pixels a side has: draws assets/icon.svg
fn draw_logo, 10
    mov [rbp+v0], rdi
    mov r12d, esi
    cvtsi2ss xmm0, esi
    divss xmm0, [l_128]
    movss [rbp+v1], xmm0            # pixels of one of its 128
    mov ecx, esi
    imul ecx, esi
    xor eax, eax
    rep stosd
    xor ebx, ebx
1:  mov eax, ebx
    imul eax, eax, 48
    lea r13, [logo_parts+rax]
    call path_begin
    movss xmm0, [rbp+v1]
    movss [matrix], xmm0
    movss [matrix+12], xmm0
    cmp dword ptr [r13+24], 0
    jne 2f
    mov rdi, r13
    call path_rect
    mov edi, offset logo_mask
    mov esi, r12d
    mov edx, r12d
    xor ecx, ecx
    call fill_mask
    jmp 3f
2:  cmp dword ptr [r13+24], 1
    jne 21f
    mov rdi, r13
    call path_rect
    jmp 22f
21: lit rdi, rsi, "m76.500 76.500 12 12m0-12-12 12"
    call path_svg
22: movss xmm0, [r13+28]
    mulss xmm0, [rbp+v1]
    mov edi, offset logo_mask
    mov esi, r12d
    mov edx, r12d
    call stroke_mask
3:  # each pixel in its colour: these go from one corner to the other, or from above to below
    xor r14d, r14d
4:  cmp r14d, r12d
    jae 8f
    xor r15d, r15d
5:  cmp r15d, r12d
    jae 7f
    mov eax, r14d
    imul eax, r12d
    add eax, r15d
    mov [rbp+v2], rax
    cmp byte ptr [logo_mask+rax], 0
    je 6f
    mov eax, [r13+44]
    test eax, eax
    jz 51f
    # how far along, of 65536
    lea eax, [r14+r15+1]
    cmp dword ptr [r13+44], 2
    jne 50f
    lea eax, [r14+r14+1]            # (the tile: its own height)
    imul eax, eax, 64
    xor edx, edx
    div r12d
    sub eax, 68
    imul eax, eax, 65536/29
    jns 52f
    xor eax, eax
    jmp 52f
50: shl eax, 16
    lea ecx, [r12+r12]
    xor edx, edx
    div ecx
52: mov edx, eax
    mov edi, [r13+32]
    mov esi, [r13+36]
    mov ecx, [r13+40]
    test ecx, ecx
    jz 53f
    # with a third colour: the second is at the place that stands beside it
    cmp dword ptr [r13+24], 1
    mov ecx, 36045                  # 0.55
    mov eax, 26214                  # 0.4
    cmove ecx, eax
    cmp edx, ecx
    jb 54f
    sub edx, ecx
    mov edi, esi
    mov esi, [r13+40]
    mov eax, 65536
    sub eax, ecx
    mov ecx, eax
54: shl edx, 16
    mov eax, edx
    xor edx, edx
    div ecx
    mov edx, eax
53: call mix
    jmp 55f
51: mov eax, [r13+32]
55: mov edx, eax
    mov rcx, [rbp+v2]
    mov rdi, [rbp+v0]
    lea rdi, [rdi+rcx*4]
    lea rcx, [logo_mask+rcx]
    mov esi, 1
    call blend_mask
6:  inc r15d
    jmp 5b
7:  inc r14d
    jmp 4b
8:  inc ebx
    cmp ebx, 7
    jb 1b
    done
.section .bss
logo_mask: .skip 128*128
.section .rodata
.balign 4
l_128: .float 128
logo_parts:                         # box, radii; 0 filled, 1 its edge, 2 the cross; half a line; colours; 1 corner to corner, 2 down
    .float 8, 8, 112, 112, 28, 28
    .long 0
    .float 0
    .long 0xFF3A3D44, 0xFF17181B, 0xFF0C0D0F, 1
    .float 9.5, 9.5, 109, 109, 26.5, 26.5
    .long 1
    .float 1.5
    .long 0xBFFFFFFF, 0x1FFFFFFF, 0x4DFFFFFF, 1
    .float 31, 31, 29, 29, 8, 8
    .long 0
    .float 0
    .long 0x33FFFFFF, 0, 0, 0
    .float 31, 68, 29, 29, 8, 8
    .long 0
    .float 0
    .long 0x33FFFFFF, 0, 0, 0
    .float 68, 31, 29, 29, 8, 8
    .long 0
    .float 0
    .long 0x33FFFFFF, 0, 0, 0
    .float 68, 68, 29, 29, 8, 8
    .long 0
    .float 0
    .long 0xFFFF8B7E, 0xFFE5484D, 0, 2
    .float 0, 0, 0, 0, 0, 0
    .long 2
    .float 2
    .long 0xFFFFFFFF, 0, 0, 0
