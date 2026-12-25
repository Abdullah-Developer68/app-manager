# What becomes of Xwayland's windows on the desktop: ordinary windows, or menus that belong to one. A pixel of theirs is one of the
# screen's: the desktop counts in units of several pixels, and a viewport says how many of those a picture is to cover.
.include "macros.inc"
.include "layer.inc"

.section .bss
.balign 8
.globl surfs, wins, to_focus, to_focus_popup, unfocus, last_focused, last_hovered
surfs: .skip 8                      # all surfaces, each with the next one
free_surfs: .skip 8
wins: .skip 8                       # all windows of X
to_focus: .skip 8                   # a window that gets the keyboard as soon as everything else is done
to_focus_popup: .skip 8
unfocus: .skip 8                    # or that nobody has it
last_focused: .skip 8               # the window that had it last
last_hovered: .skip 8               # and the one the pointer was over: menus belong to it

.section .text
# ---- pixels and units ----
# edi: units, esi: scale → eax: pixels, rounded as the desktop does
leaf pixels_for
    mov eax, edi
    imul eax, esi
    add eax, 60
    xor edx, edx
    mov ecx, 120
    div ecx
    ret
# edi: pixels, esi: scale → eax: units that fit into them, at least one
leaf units_in
    imul eax, edi, 120
    test eax, eax
    jz 9f
    xor edx, edx
    div esi
    mov r8d, eax
    inc eax
    imul eax, esi
    add eax, 60
    xor edx, edx
    mov ecx, 120
    div ecx
    cmp eax, edi
    ja 1f
    inc r8d
1:  mov eax, r8d
    test eax, eax
    jnz 9f
    inc eax
9:  ret
# edi: pixels, may be less than 0, esi: scale → eax: units, cut off
leaf units_at
    imul eax, edi, 120
    cdq
    idiv esi
    ret
# edi: units, esi: scale → eax: pixels, cut off
leaf pixels_at
    mov eax, edi
    imul eax, esi
    cdq
    mov ecx, 120
    idiv ecx
    ret

# rdi: surface, esi, edx: how large it is to be, in pixels, ecx: scale → eax, edx: the same in units
fn picture_fit, 1
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14d, ecx
    inv units_in, r12, r14
    mov r15d, eax
    inv units_in, r13, r14
    mov [rbp+v0], eax
    test r15d, r15d
    jz 9f
    test eax, eax
    jz 9f
    # A picture of a size that is not a whole number of units would have to be stretched, which blurs it: it loses its last pixel instead.
    cmp [rbx+S_BW], r12d
    jne 1f
    cmp [rbx+S_BH], r13d
    jne 1f
    inv pixels_for, r15, r14
    cmp eax, r12d
    cmova eax, r12d
    shl eax, 8
    mov r12d, eax
    mov edi, [rbp+v0]
    mov esi, r14d
    call pixels_for
    cmp eax, r13d
    cmova eax, r13d
    shl eax, 8
    mov r13d, eax
    req [rbx+S_VIEW], 1, 0, 0, r12d, r13d
    jmp 2f
1:  # (while there is still one of another size, all of it is shown)
    req [rbx+S_VIEW], 1, -256, -256, -256, -256
2:  req [rbx+S_VIEW], 2, r15d, [rbp+v0]
9:  mov eax, r15d
    mov edx, [rbp+v0]
    done

# rdi: surface of a window: it is shown at the size the window has now, together with its next picture
fn surface_fit
    mov rbx, rdi
    mov r12, [rbx+S_WIN]
    test r12, r12
    jz 9f
    mov esi, [r12+W_W]
    mov edx, [r12+W_H]
    mov ecx, [rbx+S_SCALE]
    call picture_fit
    mov r13d, eax
    mov r14d, edx
    cmp dword ptr [rbx+S_ROLE], TOPLEVEL
    jne 9f
    test r13d, r13d
    jz 8f
    test r14d, r14d
    jz 8f
    # the title bar is a part of the window, the border around it is not
    xor eax, eax
    cmp qword ptr [rbx+S_BAR], 0
    je 1f
    inv bar_fit, rbx, r13, r14
1:  mov r15d, eax
    add r14d, eax
    neg r15d
    req [rbx+S_XDG], 3, 0, r15d, r13d, r14d
8:  inv sizes_tell, rbx
9:  done
# rdi: surface of a toplevel: tells the desktop which sizes its window allows
fn sizes_tell, 3
    mov rbx, rdi
    mov r12, [rbx+S_WIN]
    inv bar_height, rbx
    mov r13d, eax
    xor r14d, r14d
    xor r15d, r15d
    mov qword ptr [rbp+v0], 0
    test dword ptr [r12+W_HINTS], 1
    jz 1f
    mov edi, [r12+W_MINW]
    call 7f
    mov r14d, eax
    mov edi, [r12+W_MINH]
    call 7f
    add eax, r13d
    mov r15d, eax
1:  test dword ptr [r12+W_HINTS], 2
    jz 3f
    mov edi, [r12+W_MAXW]
    call 7f
    # (a greatest size below the least one would be an error)
    cmp eax, r14d
    cmovl eax, r14d
    mov [rbp+v0], eax
    mov edi, [r12+W_MAXH]
    call 7f
    add eax, r13d
    cmp eax, r15d
    cmovl eax, r15d
    mov [rbp+v0+4], eax
3:  # (the least one first, unless it is above the greatest that was said before)
    req [rbx+S_TOP], 7, 0, 0
    req [rbx+S_TOP], 8, r14d, r15d
    req [rbx+S_TOP], 7, [rbp+v0], [rbp+v0+4]
    done
7:  # edi: pixels → eax: units
    test edi, edi
    jle 71f
    cmp edi, 0xffff
    ja 71f
    mov esi, [rbx+S_SCALE]
    jmp units_in
71: xor eax, eax
    ret

# ---- surfaces ----
# create_surface: id
fn ask_surface
    inv wl_pass, rbx
    mov r14, [free_surfs]
    test r14, r14
    jz 1f
    mov rax, [r14+S_NEXT]
    mov [free_surfs], rax
    jmp 2f
1:  mov edi, S_BYTES
    call alloc
    mov r14, rax
2:  mov rdi, r14
    mov ecx, S_BYTES/8
    xor eax, eax
    rep stosq
    mov rax, [surfs]
    mov [r14+S_NEXT], rax
    mov [surfs], r14
    mov r15d, [rbx+8]
    mov [r14+S_ID], r15d
    mov eax, r15d
    shl eax, 4
    mov [objects+rax+8], r14
    mov eax, [cur_scale]
    mov [r14+S_SCALE], eax
    inv wl_new, "offset wl_nobody", 0
    mov [r14+S_VIEW], eax
    req [w_views], 1, eax, r15d
    cmp dword ptr [w_fractional], 0
    je 9f
    inv wl_new, "offset scale_tells", r14
    mov [r14+S_FRAC], eax
    req [w_fractional], 1, eax, r15d
9:  done
# The scale of the screen it is on
fn scale_tells
    test esi, esi
    jnz 9f
    mov rbx, rdi
    mov eax, [rdx]
    cmp eax, 30
    jb 9f
    cmp eax, 120*16
    ja 9f
    mov [rbx+S_SCALE], eax
    call scale_known
    inv surface_fit, rbx
    # (some programs draw nothing for a long time: the picture there is changes its size at once)
    cmp dword ptr [rbx+S_ROLE], TOPLEVEL
    jne 9f
    cmp dword ptr [rbx+S_READY], 0
    je 9f
    cmp dword ptr [rbx+S_SHOWN], 0
    je 9f
    req [rbx+S_ID], 6
9:  done
# rbx: a surface: its scale is that of its screen
leaf scale_known
    mov rcx, [rbx+S_OUT]
    test rcx, rcx
    jz 9f
    cmp qword ptr [rbx+S_WIN], 0
    je 9f
    mov eax, [rbx+S_SCALE]
    cmp eax, [rcx+O_SCALE]
    je 9f
    mov [rcx+O_SCALE], eax
    jmp scale_again
9:  ret

fn surface_tells
    mov rbx, rdi
    mov r12d, [rdx]
    test rbx, rbx
    jz 9f
    cmp esi, 1
    ja 9f                           # (the scale in whole numbers: Xwayland is not to know that there is one)
    cmp r12d, OWN_IDS
    jae 9f
    cmp byte ptr [id_kinds+r12], K_OUTPUT
    jne 9f
    mov r13d, esi
    call to_x
    shl r12d, 4
    mov r12, [objects+r12+8]
    test r12, r12
    jz 9f
    test r13d, r13d
    jnz 5f
    # it is on this screen now
    mov [rbx+S_OUT], r12
    mov r14, [rbx+S_WIN]
    test r14, r14
    jz 9f
    inv window_offset, r14, r12
    cmp [last_focused], r14
    jne 1f
    inv primary_set, r14
1:  cmp dword ptr [w_fractional], 0
    jne 2f
    mov eax, [r12+O_SCALE]
    test eax, eax
    jz 9f
    mov [rbx+S_SCALE], eax
    inv surface_fit, rbx
    done
2:  call scale_known
    done
5:  cmp [rbx+S_OUT], r12
    jne 9f
    mov qword ptr [rbx+S_OUT], 0
9:  done
# rdi: a screen that is gone
leaf surfaces_leave
    mov rax, [surfs]
1:  test rax, rax
    jz 9f
    cmp [rax+S_OUT], rdi
    jne 2f
    mov qword ptr [rax+S_OUT], 0
2:  mov rax, [rax+S_NEXT]
    jmp 1b
9:  ret
# rdi: a screen that has said its scale in whole numbers
fn surfaces_scale
    mov r12, rdi
    mov rbx, [surfs]
1:  test rbx, rbx
    jz 9f
    cmp [rbx+S_OUT], r12
    jne 2f
    mov eax, [r12+O_SCALE]
    mov [rbx+S_SCALE], eax
    inv surface_fit, rbx
2:  mov rbx, [rbx+S_NEXT]
    jmp 1b
9:  done
# rdi: a screen that has moved
fn windows_offset
    mov r12, rdi
    mov rbx, [surfs]
1:  test rbx, rbx
    jz 9f
    cmp [rbx+S_OUT], r12
    jne 2f
    mov rdi, [rbx+S_WIN]
    test rdi, rdi
    jz 2f
    inv window_offset, , r12
2:  mov rbx, [rbx+S_NEXT]
    jmp 1b
9:  done
# rdi: a window, rsi: the screen it is on: its place counts from there
fn window_offset
    mov eax, [rsi+O_X]
    sub eax, [least_x]
    mov ecx, [rsi+O_Y]
    sub ecx, [least_y]
    cmp eax, [rdi+W_OX]
    jne 1f
    cmp ecx, [rdi+W_OY]
    je 9f
1:  mov edx, eax
    sub edx, [rdi+W_OX]
    add [rdi+W_X], edx
    mov edx, ecx
    sub edx, [rdi+W_OY]
    add [rdi+W_Y], edx
    mov [rdi+W_OX], eax
    mov [rdi+W_OY], ecx
    call window_place
9:  done

# ---- pictures (rbx: what Xwayland asks for, r12d: surface, r13: what we keep about it) ----
# attach: buffer, x, y
fn ask_attach
    mov eax, [rbx+8]
    mov [r13+S_LAST], eax
    xor ecx, ecx
    test eax, eax
    jz 1f
    cmp eax, OWN_IDS
    jae 1f
    shl eax, 4
    mov rcx, [objects+rax+8]        # its size
1:  mov eax, ecx
    shr rcx, 32
    cmp eax, [r13+S_BW]
    jne 2f
    cmp ecx, [r13+S_BH]
    je 4f
2:  mov [r13+S_BW], eax
    mov [r13+S_BH], ecx
    # what of it is shown depends on that
    mov rdx, [r13+S_WIN]
    test rdx, rdx
    jz 3f
    inv picture_fit, r13, [rdx+W_W], [rdx+W_H], [r13+S_SCALE]
    jmp 4f
3:  cmp dword ptr [r13+S_CURSOR], 0
    je 4f
    inv cursor_fit, r13
4:  call waits
    jno 5f
    mov dword ptr [r13+S_HOLD], 1
    mov eax, [rbx+8]
    mov [r13+S_HB], eax
    mov rax, [rbx+12]
    mov [r13+S_HX], rax
    done
5:  xor eax, eax
    cmp dword ptr [rbx+8], 0
    setne al
    mov [r13+S_SHOWN], eax
    inv wl_pass, rbx
    done
# rdi: surface that is a pointer
fn cursor_fit
    mov esi, [rdi+S_BW]
    mov edx, [rdi+S_BH]
    test esi, esi
    jz 9f
    mov ecx, [rdi+S_CURSOR]
    call picture_fit
9:  done
# → yes if the desktop has not said yet how large the window is to be: until then there must not be a picture. (Not even before it becomes
# a window: GNOME shows pictures of the graphics card once they are finished, which can be after that. It then starts over with the window.)
leaf waits
    cmp dword ptr [r13+S_CURSOR], 0
    jne 1f
    cmp dword ptr [r13+S_READY], 0
    jne 1f
    mov eax, 1
    test eax, eax
    ret
1:  xor eax, eax
    ret
# what has no use without one
fn ask_later
    call waits
    jyes 9f
    inv wl_pass, rbx
9:  done
# frame: id
fn ask_frame
    call waits
    jyes 1f
    inv wl_pass, rbx
    done
1:  mov eax, [rbx+8]
    mov [r13+S_FRAME], eax
    done
# a picture's memory is given back
fn ask_buffer_gone
    mov rax, [surfs]
1:  test rax, rax
    jz 3f
    cmp [rax+S_LAST], r12d
    jne 11f
    mov dword ptr [rax+S_LAST], 0
11: cmp dword ptr [rax+S_HOLD], 0
    je 2f
    cmp [rax+S_HB], r12d
    jne 2f
    mov dword ptr [rax+S_HOLD], 0
2:  mov rax, [rax+S_NEXT]
    jmp 1b
3:  inv wl_pass, rbx
    done
# The surface is gone
fn ask_destroy
    inv seat_forget, r13
    inv role_end, r13
    req [r13+S_VIEW], 0
    cmp dword ptr [r13+S_FRAC], 0
    je 1f
    inv wl_listen, [r13+S_FRAC], "offset wl_nobody", 0
    req [r13+S_FRAC], 0
1:  inv wl_pass, rbx
    mov eax, r12d
    shl eax, 4
    mov qword ptr [objects+rax+8], 0
    mov rax, [r13+S_WIN]
    test rax, rax
    jz 2f
    mov qword ptr [rax+W_SURF], 0
2:  mov eax, offset surfs
3:  mov rcx, [rax]
    test rcx, rcx
    jz 4f
    cmp rcx, r13
    je 31f
    lea rax, [rcx+S_NEXT]
    jmp 3b
31: mov rcx, [r13+S_NEXT]
    mov [rax], rcx
4:  mov rax, [free_surfs]
    mov [r13+S_NEXT], rax
    mov [free_surfs], r13
    done

# ---- which surface belongs to which window: both sides say a number, in any order ----
# rdi: surface that has said its number
fn surface_find
    mov rsi, rdi
    mov rax, [rsi+S_LO]
    mov rdi, [wins]
1:  test rdi, rdi
    jz 9f
    cmp dword ptr [rdi+W_LINKED], 0
    je 2f
    cmp [rdi+W_LO], rax
    je 3f
2:  mov rdi, [rdi+W_NEXT]
    jmp 1b
3:  call link
9:  done
# rdi: window that has
fn window_find
    mov rax, [rdi+W_LO]
    mov rsi, [surfs]
1:  test rsi, rsi
    jz 9f
    cmp dword ptr [rsi+S_LINKED], 0
    je 2f
    cmp [rsi+S_LO], rax
    je 3f
2:  mov rsi, [rsi+S_NEXT]
    jmp 1b
3:  call link
9:  done
fn link
    mov rbx, rdi
    mov r12, rsi
    mov rdi, [rbx+W_SURF]
    test rdi, rdi
    jz 1f
    cmp rdi, r12
    je 1f
    mov qword ptr [rdi+S_WIN], 0
    call role_end
1:  mov [rbx+W_SURF], r12
    mov [r12+S_WIN], rbx
    mov dword ptr [rbx+W_LINKED], 0
    mov dword ptr [r12+S_LINKED], 0
    inv role_try, rbx
    done

# ---- windows and menus ----
# rdi: a window: once X shows it and it has a surface, it becomes one on the desktop too
fn role_try, 1
    mov rbx, rdi
    cmp dword ptr [rbx+W_MAPPED], 0
    je 9f
    mov r12, [rbx+W_SURF]
    test r12, r12
    jz 9f
    cmp dword ptr [r12+S_ROLE], 0
    jne 9f
    # Nothing may be on it to begin with. (What is there already is shown again as soon as that is allowed.)
    cmp dword ptr [r12+S_SHOWN], 0
    je 0f
    req [r12+S_ID], 1, 0, 0, 0
    req [r12+S_ID], 6
    mov eax, [r12+S_LAST]
    mov [r12+S_HB], eax
    mov dword ptr [r12+S_HX], 0
    mov dword ptr [r12+S_HY], 0
    test eax, eax
    setnz al
    movzx eax, al
    mov [r12+S_HOLD], eax
0:  mov dword ptr [r12+S_READY], 0
    mov dword ptr [r12+S_SHOWN], 0
    mov dword ptr [r12+S_PEND], 0
    mov dword ptr [r12+S_STATE], 0
    inv wl_new, "offset xdg_tells", r12
    mov [r12+S_XDG], eax
    req [w_base], 2, eax, [r12+S_ID]
    # as large as a screen: that is meant to cover it
    mov edi, offset outs
    mov r14d, 1
1:  mov eax, [rdi+O_W]
    test eax, eax
    jz 2f
    cmp eax, [rbx+W_W]
    jne 2f
    mov eax, [rdi+O_H]
    cmp eax, [rbx+W_H]
    je 3f
2:  add rdi, O_BYTES
    cmp rdi, offset outs+OUTS*O_BYTES
    jb 1b
    xor r14d, r14d
    # a menu belongs to the window the pointer is over
    cmp dword ptr [rbx+W_KIND], POPUP
    jne 3f
    mov r13, [last_hovered]
    test r13, r13
    cmovz r13, [last_focused]
    test r13, r13
    jz 3f
    cmp r13, rbx
    je 3f
    mov r13, [r13+W_SURF]
    test r13, r13
    jz 3f
    cmp dword ptr [r13+S_ROLE], TOPLEVEL
    jne 3f
    call popup_make
    req [r12+S_ID], 6
    done
3:  call toplevel_make
    req [r12+S_ID], 6
    inv window_activate, rbx
9:  done

# rbx: window, r12: its surface, r13: the surface it belongs to
fn popup_make
    mov dword ptr [r12+S_ROLE], POPUP
    mov eax, [r13+S_SCALE]
    mov [r12+S_SCALE], eax
    inv bar_height, r13
    mov [r12+S_ABOVE], eax
    mov r14, [r13+S_WIN]
    mov rax, [r14+W_OX]
    mov [rbx+W_OX], rax
    inv wl_new, "offset wl_nobody", 0
    mov [r12+S_POS], eax
    req [w_base], 1, eax
    call popup_place
    # its place counts from the upper left corner of the window
    mov edi, [r14+W_W]
    mov esi, [r12+S_SCALE]
    call units_in
    mov r15d, eax
    mov edi, [r14+W_H]
    mov esi, [r12+S_SCALE]
    call units_in
    add eax, [r12+S_ABOVE]
    req [r12+S_POS], 2, 0, 0, r15d, eax
    req [r12+S_POS], 3, 5
    req [r12+S_POS], 4, 8
    req [r12+S_POS], 5, 3           # moved so that all of it can be seen
    inv wl_new, "offset popup_tells", r12
    mov [r12+S_TOP], eax
    req [r12+S_XDG], 2, eax, [r13+S_XDG], [r12+S_POS]
    done
# rbx: window that is a menu, r12: its surface
fn popup_place
    mov edi, [rbx+W_W]
    mov esi, [r12+S_SCALE]
    call units_at
    mov r14d, eax
    mov edi, [rbx+W_H]
    mov esi, [r12+S_SCALE]
    call units_at
    mov ecx, 1
    cmp eax, ecx
    cmovl eax, ecx
    cmp r14d, ecx
    cmovl r14d, ecx
    req [r12+S_POS], 1, r14d, eax
    mov edi, [rbx+W_X]
    sub edi, [rbx+W_OX]
    mov esi, [r12+S_SCALE]
    call units_at
    mov r14d, eax
    mov edi, [rbx+W_Y]
    sub edi, [rbx+W_OY]
    mov esi, [r12+S_SCALE]
    call units_at
    add eax, [r12+S_ABOVE]
    req [r12+S_POS], 6, r14d, eax
    done
# rbx: window, r12: its surface, r14: whether it is to cover the screen
fn toplevel_make
    mov dword ptr [r12+S_ROLE], TOPLEVEL
    inv wl_new, "offset toplevel_tells", r12
    mov [r12+S_TOP], eax
    req [r12+S_XDG], 1, eax
    cmp dword ptr [rbx+W_KIND], SPLASH
    jne 1f
    # what is shown while a program starts has one size
    mov dword ptr [rbx+W_HINTS], 3
    mov rax, [rbx+W_W]
    mov [rbx+W_MINW], rax
    mov [rbx+W_MAXW], rax
1:  inv class_tell, rbx
    inv title_tell, rbx
    test r14d, r14d
    jz 2f
    req [r12+S_TOP], 11, 0
    jmp 3f
2:  cmp dword ptr [rbx+W_STARTMAX], 0
    je 3f
    req [r12+S_TOP], 9
3:  mov dword ptr [rbx+W_STARTMAX], 0
    # GNOME draws no title bars: whoever does not draw their own gets one from us
    cmp dword ptr [rbx+W_DECOR], 1
    je 4f
    inv bar_new, r12
4:  inv sizes_tell, r12
    mov rsi, [rbx+W_TOKEN+8]
    test rsi, rsi
    jz 5f
    cmp dword ptr [w_activation], 0
    je 5f
    req_begin [w_activation], 2
    mov rdi, [rbx+W_TOKEN]
    call wl_text
    mov edi, [r12+S_ID]
    call wl_num
    req_end
5:  mov edi, [rbx+W_PARENT]
    test edi, edi
    jz 9f
    call window_of
    test rax, rax
    jz 9f
    cmp rax, rbx
    je 9f
    mov rax, [rax+W_SURF]
    test rax, rax
    jz 9f
    cmp dword ptr [rax+S_ROLE], TOPLEVEL
    jne 9f
    req [r12+S_TOP], 1, [rax+S_TOP]
9:  done
# rdi: window → r13: its surface, if that is a window on the desktop too: then yes
leaf toplevel_of
    mov r13, [rdi+W_SURF]
    test r13, r13
    jz 1f
    cmp dword ptr [r13+S_ROLE], TOPLEVEL
    jne 1f
    mov eax, 1
    test eax, eax
    ret
1:  xor eax, eax
    ret
# rdi: window → r14: the one that leads its group, or 0
leaf group_of
    xor r14d, r14d
    mov edi, [rdi+W_GROUP]
    test edi, edi
    jz 1f
    call window_of
    mov r14, rax
1:  ret
# rdi: window: which program it belongs to, by the name the desktop knows that by
fn class_tell
    mov rbx, rdi
    call toplevel_of
    jno 9f
    inv group_of, rbx
    xor edi, edi
    xor esi, esi
    cmp dword ptr [rbx+W_CLASS_LEN], 0
    jge 1f
    test r14, r14
    jz 2f
    mov rbx, r14
    cmp dword ptr [rbx+W_CLASS_LEN], 0
    jl 2f
1:  lea rdi, [rbx+W_CLASS]
    mov esi, [rbx+W_CLASS_LEN]
2:  call app_named
    test rdx, rdx
    jz 9f
    mov r14, rax
    mov r15, rdx
    req_begin [r13+S_TOP], 3
    inv wl_text, r14, r15
    req_end
9:  done
# rdi: window: its title
fn title_tell
    mov rbx, rdi
    call toplevel_of
    jno 9f
    inv group_of, rbx
    cmp dword ptr [rbx+W_NAMED], 0
    jne 1f
    test r14, r14
    jz 9f
    mov rbx, r14
    cmp dword ptr [rbx+W_NAMED], 0
    je 9f
1:  req_begin [r13+S_TOP], 2
    lea rdi, [rbx+W_TITLE]
    mov esi, [rbx+W_TITLE_LEN]
    call wl_text
    req_end
9:  done

# rdi: surface: it is no window any more
fn role_end
    mov rbx, rdi
    mov eax, [rbx+S_ROLE]
    test eax, eax
    jz 9f
    inv bar_free, rbx
    inv wl_listen, [rbx+S_TOP], "offset wl_nobody", 0
    req [rbx+S_TOP], 0
    mov dword ptr [rbx+S_TOP], 0
    cmp dword ptr [rbx+S_ROLE], POPUP
    jne 1f
    req [rbx+S_POS], 0
1:  inv wl_listen, [rbx+S_XDG], "offset wl_nobody", 0
    req [rbx+S_XDG], 0
    mov dword ptr [rbx+S_XDG], 0
    mov dword ptr [rbx+S_ROLE], 0
    mov dword ptr [rbx+S_HOLD], 0
    mov dword ptr [rbx+S_PEND], 0
    # whoever waits for a picture to be shown is told, so that they go on
    mov eax, [rbx+S_FRAME]
    test eax, eax
    jz 9f
    mov dword ptr [rbx+S_FRAME], 0
    req [rbx+S_ID], 3, eax
    req [rbx+S_ID], 6
9:  done

# ---- what the desktop says about them ----
fn toplevel_tells
    mov rbx, rdi
    mov r12, rdx
    mov r13, [rbx+S_WIN]
    test r13, r13
    jz 9f
    cmp esi, 1
    je 5f
    ja 9f
    # a new size, or 0, 0 if it may choose, and how it stands
    mov rax, [r12]
    mov dword ptr [rbx+S_PEND], 1
    mov [rbx+S_PW], rax
    mov qword ptr [rbx+S_PX], 0
    xor r14d, r14d
    mov ecx, [r12+8]
    shr ecx, 2
    lea rdx, [r12+12]
1:  test ecx, ecx
    jz 4f
    mov eax, [rdx]
    add rdx, 4
    dec ecx
    cmp eax, 1
    jne 2f
    or r14d, MAXIMIZED
2:  cmp eax, 2
    jne 3f
    or r14d, FULLSCREEN
3:  cmp eax, 4
    jne 1b
    or r14d, ACTIVE
    jmp 1b
4:  mov eax, [rbx+S_STATE]
    mov [rbx+S_STATE], r14d
    xor eax, r14d
    test eax, FULLSCREEN|MAXIMIZED
    jz 9f
    inv state_set, r13, r14
9:  done
5:  inv window_close, r13
    done

fn popup_tells
    mov rbx, rdi
    mov r13, [rbx+S_WIN]
    test r13, r13
    jz 9f
    cmp esi, 1
    ja 9f
    je 5f
    movups xmm0, [rdx]
    movups [rbx+S_PX], xmm0
    mov eax, [rbx+S_ABOVE]
    sub [rbx+S_PY], eax
    mov dword ptr [rbx+S_PEND], 1
    cmp dword ptr [rbx+S_READY], 0
    jne 9f
    # some want the keyboard
    cmp dword ptr [r13+W_FREE], 0
    jne 9f
    mov eax, [r13+W_TAKES]
    or eax, [r13+W_INPUT]
    jz 9f
    mov [to_focus], r13
    mov qword ptr [to_focus_popup], 1
9:  done
5:  # it is to go away
    xr 10, 0, [r13+W_ID]
    done

# rdi: surface: what has waited is shown
fn held_show
    mov rbx, rdi
    cmp dword ptr [rbx+S_HOLD], 0
    je 6f
    mov dword ptr [rbx+S_HOLD], 0
    xor eax, eax
    cmp dword ptr [rbx+S_HB], 0
    setne al
    mov [rbx+S_SHOWN], eax
    req [rbx+S_ID], 1, [rbx+S_HB], [rbx+S_HX], [rbx+S_HY]
    req [rbx+S_ID], 9, 0, 0, 0x7fffffff, 0x7fffffff
6:  mov eax, [rbx+S_FRAME]
    test eax, eax
    jz 61f
    mov dword ptr [rbx+S_FRAME], 0
    req [rbx+S_ID], 3, eax
61: # (GNOME takes a menu away again if this comes before its first picture)
    cmp dword ptr [rbx+S_SHOWN], 0
    je 9f
    req [rbx+S_ID], 6
9:  done

# Everything has been said: the size applies from the next picture on
fn xdg_tells, 1
    test esi, esi
    jnz 9f
    mov rbx, rdi
    mov eax, [rdx]
    req [rbx+S_XDG], 4, eax
    mov dword ptr [rbx+S_READY], 1
    cmp dword ptr [rbx+S_PEND], 0
    je 5f
    mov dword ptr [rbx+S_PEND], 0
    mov r12, [rbx+S_WIN]
    test r12, r12
    jz 5f
    mov edi, [rbx+S_PX]
    call 7f
    add eax, [r12+W_OX]
    mov [r12+W_X], eax
    mov edi, [rbx+S_PY]
    call 7f
    add eax, [r12+W_OY]
    mov [r12+W_Y], eax
    # (a size that fits already stays: windows do not like to change for nothing)
    mov r13d, [rbx+S_PW]
    test r13d, r13d
    jle 1f
    mov edi, [r12+W_W]
    call 8f
    mov [r12+W_W], eax
1:  mov r13d, [rbx+S_PH]
    test r13d, r13d
    jle 2f
    cmp dword ptr [rbx+S_ROLE], TOPLEVEL
    jne 11f
    inv bar_height, rbx
    sub r13d, eax
    mov ecx, BAR_HIGH
    cmp r13d, ecx
    cmovl r13d, ecx
    # (without a bar, the size is as it was said)
    test eax, eax
    cmovz r13d, [rbx+S_PH]
11: mov edi, [r12+W_H]
    call 8f
    mov [r12+W_H], eax
2:  inv window_place, r12
    inv surface_fit, rbx
5:  inv held_show, rbx
9:  done
7:  # edi: units, not below 0 → eax: pixels
    xor eax, eax
    test edi, edi
    cmovs edi, eax
    mov esi, [rbx+S_SCALE]
    jmp pixels_at
8:  # edi: pixels now, r13d: units wanted → eax: pixels then
    mov [rbp+v0], edi
    mov esi, [rbx+S_SCALE]
    push rax
    call units_in
    pop rcx
    cmp eax, r13d
    mov eax, [rbp+v0]
    je 81f
    mov edi, r13d
    mov esi, [rbx+S_SCALE]
    jmp pixels_for
81: ret

# ---- coming up in front ----
.section .bss
.balign 8
waiting: .skip 16*8                 # objects that are asked for a permission, and the window it is for
.section .text
# rdi: window: the desktop lets it come up when the one in use asks for that
fn window_activate
    mov rbx, rdi
    cmp dword ptr [w_activation], 0
    je 9f
    mov rdi, [last_focused]
    test rdi, rdi
    jz 9f
    mov r12, [rdi+W_SURF]
    test r12, r12
    jz 9f
    xor r14d, r14d
1:  cmp qword ptr [waiting+r14*8], 0
    je 2f
    inc r14d
    cmp r14d, 16
    jb 1b
    done
2:  mov [waiting+r14*8], rbx
    lea rsi, [waiting+r14*8]
    inv wl_new, "offset permit_tells"
    mov r13d, eax
    req [w_activation], 1, r13d
    cmp dword ptr [key_serial], 0
    je 3f
    req r13d, 0, [key_serial], [x_seat]
3:  req r13d, 2, [r12+S_ID]
    req r13d, 3
9:  done
fn permit_tells
    test esi, esi
    jnz 9f
    mov r14, rdi
    mov r13d, ecx
    lea rbx, [rdx+4]
    mov r12d, [rdx]
    dec r12d
    mov r15, [r14]
    mov qword ptr [r14], 0
    test r15, r15
    jle 1f                          # (it is gone)
    mov r15, [r15+W_SURF]
    test r15, r15
    jz 1f
    req_begin [w_activation], 2
    inv wl_text, rbx, r12
    mov edi, [r15+S_ID]
    call wl_num
    req_end
1:  req r13d, 4
9:  done
# rdi: a window that is gone
leaf activate_forget
    xor ecx, ecx
1:  cmp [waiting+rcx*8], rdi
    jne 2f
    mov qword ptr [waiting+rcx*8], -1
2:  inc ecx
    cmp ecx, 16
    jb 1b
    ret
