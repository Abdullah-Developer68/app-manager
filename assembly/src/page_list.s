# The page with the applications.
.include "macros.inc"
.include "ui.inc"

.section .bss
.balign 16
scaled_map: .skip 24*1024           # picture, pixels of a side, the picture in that size
scaled_heap: .skip 8
scaled_at: .skip 8
.balign 8
any_newer: .skip 8                  # some application has a newer version: its row needs room for an arrow
.globl any_newer

fn list_page
    call find_newer
    cmp qword ptr [row_count], 0
    jne 1f
    cmp qword ptr [filter], F_UPDATES
    jne 9f
    cmp qword ptr [part_count], 0
    jne 2f
9:  mov qword ptr [scroll_max], 0
    call empty_page
    done
1:  cmp qword ptr [filter], F_UPDATES
    je 2f
    cmp qword ptr [filter], F_SCALED
    je 3f
    call list_head
    mov rdi, [row_count]
    mov esi, offset app_row
    call list_rows
    done
2:  call updates_head
    mov rdi, [row_count]
    mov rax, [part_count]
    test rax, rax
    jz 21f
    lea rdi, [rdi+rax+1]
21: mov esi, offset update_row
    call list_rows
    done
3:  call scaled_head
    mov rdi, [row_count]
    mov esi, offset scaled_row
    call list_rows
    done
fn find_newer
    xor ecx, ecx
    mov rax, [apps]
    test rax, rax
    jz 9f
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
1:  test r12, r12
    jz 9f
    mov rax, [rbx]
    add rbx, 8
    dec r12
    cmp qword ptr [rax+APP_UPDATE], 0
    je 1b
    mov ecx, 1
9:  mov [any_newer], rcx
    done

# Below the head of the page. rdi: how many rows, rsi: draws one: called with its place in edi, and x, y, w in esi, edx, ecx
fn list_rows, 8
    mov r12, rdi
    mov r13, rsi
    mov eax, [page]
    mov ecx, [page+4]
    add ecx, 32*U
    mov edx, [page+8]
    mov esi, [page+12]
    sub esi, 32*U
    at eax, ecx, edx, esi
    mov r14d, esi                   # how high it is
    # as far as it can go
    movsxd rax, dword ptr [row_h]
    imul rax, r12
    lea rax, [rax+12*U]
    sub rax, r14
    mov ecx, 0
    cmovs rax, rcx
    mov [scroll_max], rax
    cmp [scroll], rax
    jbe 1f
    mov [scroll], rax
1:  mov edi, offset do_nothing
    mov esi, offset scroll
    mov edx, Z_SCROLL
    xor ecx, ecx
    xor r8d, r8d
    call zone
    lea rdi, [rbp+v3]
    call view_in
    # the rows that can be seen
    mov rax, [scroll]
    sub rax, 6*U
    mov ecx, 0
    cmovs rax, rcx
    xor edx, edx
    mov ecx, [row_h]
    div rcx
    mov rbx, rax
2:  cmp rbx, r12
    jae 3f
    mov edx, ebx
    imul edx, [row_h]
    add edx, [page+4]
    add edx, 38*U
    sub edx, [scroll]
    mov eax, edx
    call dev
    cmp eax, [view+12]              # (not `clip`: its place is needed even if it is not drawn again)
    jge 3f
    mov edi, ebx
    mov esi, [page]
    mov ecx, [page+8]
    call r13
    inc rbx
    jmp 2b
3:  # how far down it is, at the right edge
    mov rcx, [scroll_max]
    test rcx, rcx
    jz 4f
    mov r15d, r14d
    sub r15d, 8*U                   # the way
    mov eax, r15d
    imul rax, r14
    add rcx, r14
    xor edx, edx
    div rcx
    mov ecx, 28*U
    cmp eax, ecx
    cmovb eax, ecx
    mov ebx, eax                    # its height
    sub r15d, ebx
    mov eax, r15d
    imul rax, [scroll]
    xor edx, edx
    div qword ptr [scroll_max]
    add eax, [page+4]
    add eax, 36*U
    mov ecx, [page]
    add ecx, [page+8]
    sub ecx, 6*U
    mov edx, eax
    at ecx, edx, 4*U, ebx
    mov edi, [pal+P_TEXT3]
    movss xmm0, [l_07]
    call faded
    mov edi, eax
    mov esi, 2*U
    call box_fill
4:  lea rdi, [rbp+v3]
    call view_out
    done
.section .rodata
.balign 4
l_07: .float 0.7

# The line under the head of a page. Changes the box.
leaf head_line
    mov eax, [page]
    mov ecx, [page+4]
    add ecx, 31*U
    mov edx, [page+8]
    at eax, ecx, edx, U
    fill P_DIVIDER
    ret

# ---- its columns ----
# → r12: where the last one ends, eax: how much room that and the arrow take
leaf last_columns
    mov r12d, [page]
    add r12d, [page+8]
    sub r12d, 10*U
    mov eax, 36*U
    cmp qword ptr [any_newer], 0
    je 1f
    mov eax, 68*U
1:  ret
fn list_head
    call head_line
    mov r13d, [page+4]
    call last_columns
    sub r12d, eax
    sub r12d, 112*U
    lit rdi, rsi, "Updated"
    lea edx, [r12+20*U]
    mov ecx, 92*U
    mov r8d, 3
    call head
    sub r12d, 84*U
    lit rdi, rsi, "Size"
    mov edx, r12d
    mov ecx, -84*U
    mov r8d, 2
    call head
    cmp qword ptr [wide], 0
    je 1f
    sub r12d, 92*U
    lit rdi, rsi, "From"
    mov edx, r12d
    mov ecx, 92*U
    mov r8d, 1
    call head
1:  lit rdi, rsi, "Name"
    mov edx, [page]
    add edx, 18*U
    mov ecx, r12d
    sub ecx, edx
    xor r8d, r8d
    call head
    done
# One title. rdi, rsi: words, edx: x, ecx: width, below 0 when it stands at the right end of it, r8d: which column
fn head, 6
    mov [rbp+v0], rdi
    mov [rbp+v1], rsi
    mov r12d, edx
    mov r13d, ecx
    mov ebx, r8d
    mov eax, r13d
    neg eax
    cmovs eax, r13d
    mov ecx, [page+4]
    at r12d, ecx, eax, 31*U
    mov edi, offset do_sort
    mov esi, ebx
    mov edx, C_HAND<<8
    xor ecx, ecx
    xor r8d, r8d
    call zone
    mov r14d, eax
    style 12*U, REGULAR, P_TEXT2
    test r14d, HOT
    jnz 1f
    cmp [sort_column], rbx
    jne 2f
1:  mov eax, [pal+P_TEXT]
    mov [ts_color], eax
2:  mov r14d, [page+4]
    add r14d, 6*U
    inv text_width, [rbp+v0], [rbp+v1]
    mov r15d, eax
    test r13d, r13d
    jns 3f
    # at the right end, with the arrow behind it
    sub r12d, r13d
    sub r12d, eax
    cmp [sort_column], rbx
    jne 3f
    sub r12d, 16*U
3:  mov edx, r12d
    mov ecx, r14d
    inv put, [rbp+v0], [rbp+v1]
    cmp [sort_column], rbx
    jne 9f
    mov edi, I_UP
    cmp qword ptr [sort_reversed], 0
    je 4f
    mov edi, I_DOWN
4:  lea esi, [r12+r15+4*U]
    lea edx, [r14+3*U+U/2]
    mov ecx, 12*U
    mov r8d, [pal+P_TEXT2]
    call icon
9:  done

# ---- a row ----
# The part all rows have: the ground under it, the icon and the name. rdi: application, esi, edx, ecx: x, y, w, r8d: how much of the room
# the name may take, of 100 → eax: where the name ends
fn row_begin, 6
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov [rbp+v0], r8d
    mov r14d, ecx
    lea eax, [r12+6*U]
    lea ecx, [r14-12*U]
    mov edx, [row_h]
    at eax, r13d, ecx, edx
    mov edi, offset do_select
    mov rsi, rbx
    xor edx, edx
    xor ecx, ecx
    xor r8d, r8d
    call zone
    mov r15d, eax
    mov rdi, rbx
    call is_selected
    jno 1f
    fill P_PRESSED, RADIUS
    jmp 2f
1:  test r15d, HOT
    jz 2f
    fill P_HOVER, RADIUS
2:  mov rdi, rbx
    lea esi, [r12+18*U]
    lea edx, [r13+8*U]
    mov ecx, 26*U
    call app_icon
    done
# rdi: application → yes if it is the one that is selected
leaf is_selected
    mov rdx, [sel_key]
    mov rcx, [sel_key+8]
    mov rsi, [rdi+APP_KEY+8]
    mov rdi, [rdi+APP_KEY]
    jmp str_eq
# The name. rdi: application, esi: x, edx: y of the row, ecx: how wide it may be → eax: how wide it is
fn row_name
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14d, ecx
    style 13*U, MEDIUM, P_TEXT
    mov r8d, r14d
    mov edx, r12d
    lea ecx, [r13+11*U+U/2]
    inv put_cut, [rbx+APP_NAME], [rbx+APP_NAME+8]
    done
# What stands behind the name, smaller. rdi, rsi: text, edx: x, ecx: y of the row, r8d: how wide it may be
leaf row_aside
    push rdi
    style 12*U, REGULAR, P_TEXT3
    pop rdi
    add ecx, 11*U+U/2
    jmp put_cut
# A cell. rdi, rsi: text, edx: x, or where it ends if that is below 0, ecx: y of the row
leaf row_cell
    push rdi
    style 12*U, REGULAR, P_TEXT2
    pop rdi
    add ecx, 11*U+U/2
    test edx, edx
    jns put
    neg edx
    jmp put_right

# edi: place in `rows`, esi, edx, ecx: x, y, w
fn app_row, 8
    mov eax, edi
    mov rbx, [rows+rax*8]
    mov r12d, esi
    mov r13d, edx
    mov [rbp+v0], ecx
    mov rdi, rbx
    call work_for
    mov r15, rax
    test rax, rax
    jz 1f
    mov dword ptr [opacity], 153
1:  mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    mov ecx, [rbp+v0]
    call row_begin
    # from right to left
    lea r14d, [r12-10*U]
    add r14d, [rbp+v0]
    test r15, r15
    jz 2f
    lea esi, [r14-24*U+U/2]
    lea edx, [r13+13*U+U/2]
    mov ecx, 15*U
    mov r8d, [pal+P_TEXT2]
    call spinner
    jmp 4f
2:  lea eax, [r14-32*U]
    lea ecx, [r13+5*U]
    at eax, ecx, 32*U, 32*U
    cmp qword ptr [rbx+APP_LOCKED+8], 0
    je 3f
    mov edi, offset do_select
    mov rsi, rbx
    xor edx, edx
    mov rcx, [rbx+APP_LOCKED]
    mov r8, [rbx+APP_LOCKED+8]
    call zone
    mov edi, I_LOCK
    mov ecx, 14*U
    mov r8d, [pal+P_TEXT3]
    call icon_mid
    jmp 4f
3:  mov edi, offset do_delete
    mov rsi, rbx
    mov edx, Z_TAB|C_HAND<<8
    lit rcx, r8, "Delete"
    call zone
    mov r8d, [pal+P_TEXT3]
    test eax, FOCUSED
    jz 31f
    push rax
    push r8
    mov esi, RADIUS
    call box_ring
    pop r8
    pop rax
31: test eax, HOT
    jz 32f
    mov edi, [pal+P_DANGER]
    movss xmm0, [l_014]
    test eax, DOWN
    jz 311f
    movss xmm0, [l_024]
311: call faded
    mov edi, eax
    mov esi, RADIUS
    call box_fill
    mov r8d, [pal+P_DANGER]
32: mov edi, I_TRASH
    mov ecx, 16*U
    call icon_mid
4:  sub r14d, 36*U
    cmp qword ptr [any_newer], 0
    je 5f
    sub r14d, 32*U
    cmp qword ptr [rbx+APP_UPDATE], 0
    je 5f
    mov rdi, rbx
    call can_update
    jz 5f
    lea ecx, [r13+5*U]
    at r14d, ecx, 32*U, 32*U
    call sb_begin
    say_ "Update "
    inv sb_str, [rbx+APP_NAME], [rbx+APP_NAME+8]
    say_ ": "
    mov rdi, [rbx+APP_UPDATE]
    call sb_versions
    call sb_end
    mov rcx, rax
    mov r8, rdx
    mov edi, offset do_update
    mov rsi, rbx
    mov edx, I_UPDATE
    mov r9d, 16*U
    call icon_button
5:  # when, how large, from where
    sub r14d, 112*U
    call sb_begin
    inv sb_when, [rbx+APP_CHANGED]
    call sb_peek
    mov rdi, rax
    mov rsi, rdx
    lea edx, [r14+20*U]
    mov ecx, r13d
    call row_cell
    call sb_begin
    cmp qword ptr [rbx+APP_SIZE], -1
    jne 51f
    say_ "–"
    jmp 52f
51: inv sb_size, [rbx+APP_SIZE]
52: call sb_peek
    mov rdi, rax
    mov rsi, rdx
    mov edx, r14d
    neg edx
    mov ecx, r13d
    call row_cell
    sub r14d, 84*U
    cmp qword ptr [wide], 0
    je 6f
    sub r14d, 92*U
    mov rax, [rbx+APP_SOURCE]
    shl eax, 4
    mov edx, r14d
    mov ecx, r13d
    inv row_cell, [source_names+rax], [source_names+rax+8]
6:  # and in what is left the name, its scale, and what it is
    add r12d, 56*U
    sub r14d, 12*U
    sub r14d, r12d                  # room
    imul ecx, r14d, 3
    shr ecx, 2
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    call row_name
    add eax, 10*U
    add r12d, eax
    sub r14d, eax
    cmp qword ptr [rbx+APP_PERCENT], 0
    je 7f
    mov rdi, [rbx+APP_PERCENT]
    mov esi, r12d
    lea edx, [r13+12*U]
    call scale_badge
    add eax, 10*U
    add r12d, eax
    sub r14d, eax
7:  # what is being done with it; where it lies if another one has the same name; or what it is
    test r15, r15
    jz 71f
    mov rdi, r15
    call work_step
    jmp 8f
71: mov rdi, rbx
    call has_twin
    jz 72f
    call sb_begin
    inv app_identifier, rbx
    inv sb_tilde, rax, rdx
    call sb_peek
    jmp 8f
72: ldstr rax, rdx, rbx+APP_NOTE
    test rdx, rdx
    jnz 8f
    ldstr rax, rdx, rbx+APP_SUMMARY
8:  mov rdi, rax
    mov rsi, rdx
    mov edx, r12d
    mov ecx, r13d
    mov r8d, r14d
    call row_aside
    mov dword ptr [opacity], 255
    done
.section .rodata
.balign 4
l_014: .float 0.14
l_024: .float 0.24
.globl l_07

# rdi: application → yes if another one that is shown has the same name
fn has_twin
    mov r12, rdi
    xor ebx, ebx
    mov r13, [r12+APP_NAME+8]
1:  cmp rbx, [row_count]
    jae 9f
    mov rax, [rows+rbx*8]
    inc rbx
    cmp rax, r12
    je 1b
    cmp [rax+APP_NAME+8], r13
    jne 1b
    inv str_eq, [rax+APP_NAME], [rax+APP_NAME+8], [r12+APP_NAME], r13
    jno 1b
    yes
9:  no

# rdi: percent, esi: x, edx: y → eax: how wide it is
fn scale_badge
    mov ebx, edi
    mov r12d, esi
    mov r13d, edx
    style 11*U, REGULAR, P_TEXT2
    call sb_begin
    inv sb_num, rbx
    say_ " %"
    call sb_peek
    mov rbx, rax
    mov r15, rdx
    inv text_width, rbx, r15
    lea r14d, [rax+28*U]
    at r12d, r13d, r14d, 18*U
    edge P_BORDER, ROUND
    mov edi, I_SCALING
    lea esi, [r12+7*U]
    lea edx, [r13+4*U]
    mov ecx, 10*U
    mov r8d, [pal+P_TEXT3]
    call icon
    line_height 16*U
    lea edx, [r12+21*U]
    lea ecx, [r13+U]
    inv put, rbx, r15
    line_height 19*U
    mov eax, r14d
    done

# ---- an application's picture, or its initial on a tile when it has none ----
# rdi: application, esi: x, edx: y, ecx: size
fn app_icon, 6
    cmp dword ptr [dry], 0
    jne 9f
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14d, ecx
    mov r15, [rbx+APP_PICTURE]
    test r15, r15
    jz 5f
    mov eax, r12d
    call dev
    mov [rbp+v0], eax
    mov eax, r13d
    call dev
    mov [rbp+v0+4], eax
    lea eax, [r12+r14]
    call dev
    sub eax, [rbp+v0]
    mov [rbp+v1], eax               # pixels of a side
    mov edi, [rbp+v0]
    mov esi, [rbp+v0+4]
    lea edx, [rdi+rax]
    lea ecx, [rsi+rax]
    call in_clip
    jno 9f
    mov rdi, r15
    mov esi, [rbp+v1]
    call scaled
    test rax, rax
    jz 5f
    # in the middle, if it is no square
    mov esi, [rax]
    mov edx, [rax+4]
    mov ecx, [rbp+v1]
    sub ecx, esi
    sar ecx, 1
    add ecx, [rbp+v0]
    mov r8d, [rbp+v1]
    sub r8d, edx
    sar r8d, 1
    add r8d, [rbp+v0+4]
    lea rdi, [rax+8]
    call blit
    done
5:  at r12d, r13d, r14d, r14d
    imul r15d, r14d, 24
    mov eax, r15d
    mov ecx, 100
    xor edx, edx
    div ecx
    mov r15d, eax                   # its corners
    mov edi, [pal+P_RAISED]
    mov esi, r15d
    call box_fill
    mov edi, [pal+P_BORDER]
    mov esi, r15d
    call box_edge
    cmp qword ptr [rbx+APP_CLI], 0
    je 6f
    imul eax, r14d, 52
    mov ecx, 100
    xor edx, edx
    div ecx
    mov ecx, eax
    mov edi, I_TERMINAL
    mov r8d, [pal+P_TEXT2]
    call icon_mid
    done
6:  imul eax, r14d, 46
    mov ecx, 100
    xor edx, edx
    div ecx
    mov [ts_size], eax
    mov dword ptr [ts_font], SEMIBOLD
    mov eax, [pal+P_TEXT2]
    mov [ts_color], eax
    # its first letter or digit, as a capital
    ldstr r12, r13, rbx+APP_NAME
    add r13, r12
7:  cmp r12, r13
    jae 9f
    mov rdi, r12
    call utf8_get
    mov r14d, eax
    add r12, rdx
    call is_alnum
    jno 7b
    mov eax, r14d
    call char_upper
    mov r14d, eax
    call sb_begin
    mov edi, r14d
    call sb_utf8
    call sb_peek
    inv put_mid, rax, rdx
9:  done
# eax: a character → eax: as a capital (Latin, Greek, Cyrillic)
leaf char_upper
    lea ecx, [rax-'a']
    cmp ecx, 25
    jbe 1f
    lea ecx, [rax-0xe0]
    cmp ecx, 0x1e
    ja 2f
    cmp eax, 0xf7
    je 9f
1:  sub eax, 32
    ret
2:  lea ecx, [rax-0x100]
    cmp ecx, 0x7f
    ja 3f
    lea ecx, [rax-0x139]            # the capital is the even one of two, except among these
    cmp ecx, 0xf
    jbe 21f
    lea ecx, [rax-0x179]
    cmp ecx, 5
    jbe 21f
    and eax, -2
    ret
21: dec eax
    or eax, 1
    ret
3:  lea ecx, [rax-0x3b1]
    cmp ecx, 24
    jbe 1b
    lea ecx, [rax-0x430]
    cmp ecx, 31
    jbe 1b
    lea ecx, [rax-0x450]
    cmp ecx, 15
    ja 9f
    sub eax, 80
9:  ret

# rdi: a picture (width, height, pixels), esi: pixels of a side → rax: the same so that it fits into that
fn scaled, 4
    mov r12, rdi
    mov r13d, esi
    mov rax, rdi
    shr rax, 4
    imul rax, rax, 0x5E3779B1
    lea ecx, [rsi+rsi*4]
    add rax, rcx
    shr rax, 7
1:  and eax, 1023
    lea ebx, [rax+rax*2]
    lea rbx, [scaled_map+rbx*8]
    cmp qword ptr [rbx], 0
    je 2f
    cmp [rbx], r12
    jne 11f
    cmp [rbx+8], r13
    jne 11f
    mov rax, [rbx+16]
    done
11: inc eax
    jmp 1b
2:  # its size: as large as fits, but not larger than it is
    mov r14d, [r12]
    mov r15d, [r12+4]
    test r14d, r14d
    jz 9f
    test r15d, r15d
    jz 9f
    cmp r14d, r15d
    mov eax, r14d
    cmovb eax, r15d                 # its longer side
    mov ecx, eax
    mov eax, r14d
    imul eax, r13d
    xor edx, edx
    div ecx
    mov [rbp+v0], eax
    mov eax, r15d
    imul eax, r13d
    xor edx, edx
    div ecx
    mov [rbp+v0+4], eax
    mov edx, 1
    cmp dword ptr [rbp+v0], 0
    jne 21f
    mov [rbp+v0], edx
21: cmp dword ptr [rbp+v0+4], 0
    jne 22f
    mov [rbp+v0+4], edx
22: mov eax, [rbp+v0]
    imul eax, [rbp+v0+4]
    lea rax, [rax*4+23]
    and rax, -16
    mov rcx, [scaled_at]
    test rcx, rcx
    jnz 3f
    push rax
    push rax
    call scaled_forget
    pop rax
    pop rax
    mov rcx, [scaled_at]
3:  add rax, rcx
    mov rdx, [scaled_heap]
    add rdx, 0x4000000
    cmp rax, rdx
    ja 9f
    mov [scaled_at], rax
    mov [rbx], r12
    mov [rbx+8], r13
    mov [rbx+16], rcx
    mov eax, [rbp+v0]
    mov [rcx], eax
    mov edx, [rbp+v0+4]
    mov [rcx+4], edx
    lea rdi, [r12+8]
    mov esi, r14d
    lea r9, [rcx+8]
    mov ecx, eax
    mov r8d, edx
    mov edx, r15d
    call resize
    mov rax, [rbx+16]
    done
9:  no
# The pictures are others now, or the screen has another scale
leaf scaled_forget
    cmp qword ptr [scaled_heap], 0
    jne 1f
    mov edi, 0x4000000
    sub rsp, 8
    call map_private
    add rsp, 8
    mov [scaled_heap], rax
1:  mov rax, [scaled_heap]
    mov [scaled_at], rax
    mov edi, offset scaled_map
    mov ecx, 3*1024
    xor eax, eax
    rep stosq
    ret

# ---- nothing to show ----
fn empty_page, 10
    cmp qword ptr [query_len], 0
    jne 2f
    cmp qword ptr [apps], 0
    jne 3f
    lit r12, r13, "Looking for your apps"
    lit r14, r15, "Debian, Flatpak, Snap, AppImage and those installed by hand."
    mov ebx, -1
    jmp 7f
2:  cmp qword ptr [apps], 0
    je 7f
    call sb_begin
    say_ "Nothing found for “"
    inv sb_str, "offset query", [query_len]
    say_ "”"
    call sb_end
    mov r12, rax
    mov r13, rdx
    lit r14, r15, "Try part of the name."
    mov ebx, I_SEARCH
    cmp qword ptr [filter], F_ALL
    je 7f
    call sb_begin
    say_ "Only “"
    mov rax, [filter]
    shl eax, 4
    inv sb_str, [filter_titles+rax], [filter_titles+rax+8]
    say_ "” was searched."
    call sb_end
    mov r14, rax
    mov r15, rdx
    jmp 7f
3:  cmp qword ptr [filter], F_UPDATES
    jne 4f
    call no_updates
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    mov ebx, eax
    jmp 7f
4:  cmp qword ptr [filter], F_SCALED
    jne 5f
    lit r12, r13, "No app has its own scale"
    lit r14, r15, "They all follow the screen. Select an app to give it another scale in the panel on the right."
    mov ebx, I_SCALING
    jmp 7f
5:  lit r12, r13, "Nothing here"
    lit r14, r15, "No application on this computer was installed this way."
    mov ebx, I_PACKAGE
7:  # icon, title, text, and what can be done about it, in the middle
    mov dword ptr [rbp+v0], 0       # a button
    cmp qword ptr [query_len], 0
    jne 72f
    cmp qword ptr [apps], 0
    je 72f
    cmp qword ptr [filter], F_SCALED
    je 71f
    cmp qword ptr [filter], F_UPDATES
    jne 72f
    call asking_any
    test rax, rax
    jnz 72f
71: mov dword ptr [rbp+v0], 1
72: style 12*U, REGULAR, P_TEXT2
    mov eax, [page+8]
    sub eax, 48*U
    mov [rbp+v4], eax
    mov dword ptr [dry], 1
    mov r8d, eax
    inv put_wrap, r14, r15, 0, 0
    mov dword ptr [dry], 0
    mov [rbp+v3], eax
    add eax, 67*U                   # 28 + 8 + 4 + 19 + 8
    cmp dword ptr [rbp+v0], 0
    je 73f
    add eax, 50*U
73: mov ecx, [page+12]
    sub ecx, eax
    sar ecx, 1
    add ecx, [page+4]
    mov [rbp+v1], ecx               # y
    mov eax, [page+8]
    sar eax, 1
    add eax, [page]
    mov [rbp+v2], eax               # its middle
    cmp ebx, -1
    je 74f
    lea esi, [rax-14*U]
    mov edx, ecx
    mov edi, ebx
    mov ecx, 28*U
    mov r8d, [pal+P_TEXT3]
    call icon
    jmp 75f
74: lea esi, [rax-13*U]
    lea edx, [rcx+U]
    mov ecx, 26*U
    mov r8d, [pal+P_TEXT3]
    call spinner
75: mov ecx, [rbp+v1]
    add ecx, 40*U
    mov eax, [page]
    mov edx, [page+8]
    at eax, ecx, edx, 19*U
    style 15*U, SEMIBOLD, P_TEXT
    inv put_mid, r12, r13
    style 12*U, REGULAR, P_TEXT2
    inv text_width, r14, r15
    cmp eax, [rbp+v4]
    jg 76f
    add dword ptr [bx_y], 27*U
    inv put_mid, r14, r15
    jmp 77f
76: mov edx, [page]
    add edx, 24*U
    mov ecx, [rbp+v1]
    add ecx, 67*U
    mov r8d, [rbp+v4]
    inv put_wrap, r14, r15
77: cmp dword ptr [rbp+v0], 0
    je 9f
    lit r12, r13, "Look again"
    mov ebx, offset do_refresh
    cmp qword ptr [filter], F_UPDATES
    je 78f
    lit r12, r13, "Choose an app"
    mov ebx, offset do_choose
78: mov dword ptr [ts_size], 13*U
    inv button_width, r12, r13
    mov ecx, eax
    sar ecx, 1
    mov edx, [rbp+v2]
    sub edx, ecx
    mov ecx, [rbp+v1]
    add ecx, 83*U
    add ecx, [rbp+v3]
    at edx, ecx, eax, 34*U
    xor r8d, r8d
    inv button, r12, r13, 0, rbx
9:  done
