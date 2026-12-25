# The settings, the notices in the corner, and the words under the pointer.
.include "macros.inc"
.include "ui.inc"

.section .bss
.balign 8
settings_scroll: .skip 8
set_w: .skip 4

strs look_choices, "System", "Dark", "Light"
strs glass_choices, "Frosted", "Clear", "Solid"
strs data_choices, "App only", "App and data"
strs glass_texts, "Your wallpaper, blurred, behind everything.", "The windows behind show through. GNOME cannot blur them.", "No glass: one plain colour."

fn settings_page
    mov edi, offset settings_all
    mov esi, offset settings_scroll
    call scrolled
    done
# edi: where it begins → eax: where it ends
fn settings_all
    lea r12d, [rdi+24*U]
    mov eax, [page+8]
    sub eax, 48*U
    mov ecx, 720*U
    cmp eax, ecx
    cmovg eax, ecx
    mov [set_w], eax
    lit rdi, rsi, "Appearance"
    lit rdx, rcx, "System follows Zorin’s light or dark setting."
    mov r8d, I_CONTRAST
    mov r9d, offset setting_look
    call setting_row
    mov r12d, eax
    mov eax, [pref_glass]
    shl eax, 4
    mov rdx, [glass_texts+rax]
    mov rcx, [glass_texts+rax+8]
    lit rdi, rsi, "Glass"
    mov r8d, I_SPARKLES
    mov r9d, offset setting_glass
    call setting_row
    mov r12d, eax
    lit rdi, rsi, "When deleting"
    lit rdx, rcx, "What the dialog starts on. You can change it each time."
    mov r8d, I_TRASH
    mov r9d, offset setting_data
    call setting_row
    mov r12d, eax
    add r12d, 16*U
    style 12*U, REGULAR, P_TEXT3
    line_height 18*U
    mov edx, [page]
    add edx, 24*U
    put_lit edx, r12d, "App Manager 0.3.0, written in assembly"
    mov edx, [page]
    add edx, 24*U
    lea ecx, [r12+18*U]
    mov r8d, [set_w]
    lit rdi, rsi, "Data and hand-installed apps go to the Trash. Apps from Debian, Flatpak and Snap are uninstalled for good."
    call put_wrap
    line_height 19*U
    lea eax, [r12+rax+42*U]
    done
.section .rodata
.balign 8                           # words, where the choice is kept, what a click does with it
setting_look: .quad look_choices, pref_look
setting_glass: .quad glass_choices, pref_glass
setting_data: .quad data_choices, pref_data
# One of them at r12d. rdi, rsi: title, rdx, rcx: text, r8d: icon, r9: see above → eax: where the next one goes
fn setting_row, 10
    ststr rbp+v1, rdi, rsi
    ststr rbp+v3, rdx, rcx
    mov [rbp+v4], r8
    mov [rbp+v5], r9
    # how wide the choices are, and how high the text beside them
    mov eax, [dry]
    mov [rbp+v6], eax
    mov dword ptr [dry], 1
    mov rdi, [r9]
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call segmented
    mov r13d, eax
    mov r14d, [set_w]
    sub r14d, r13d
    sub r14d, 84*U                  # 17 on both sides, the icon, 16 between them
    style 12*U, REGULAR, P_TEXT2
    mov r8d, r14d
    inv put_wrap, [rbp+v3], [rbp+v2], 0, 0
    mov r15d, eax
    mov eax, [rbp+v6]
    mov [dry], eax
    # the card
    mov eax, [page]
    add eax, 24*U
    mov ecx, [set_w]
    lea edx, [r15+45*U]             # 19 for the title and 26 around it
    mov ebx, eax
    at ebx, r12d, ecx, edx
    fill P_RAISED, PANEL_RADIUS
    edge P_BORDER, PANEL_RADIUS
    mov edi, [rbp+v4]
    lea esi, [rbx+17*U]
    lea edx, [r15+27*U]
    sar edx, 1
    add edx, r12d
    mov ecx, 18*U
    mov r8d, [pal+P_TEXT2]
    call icon
    style 13*U, REGULAR, P_TEXT
    lea edx, [rbx+51*U]
    lea ecx, [r12+13*U]
    inv put, [rbp+v1], [rbp+v0]
    style 12*U, REGULAR, P_TEXT2
    lea edx, [rbx+51*U]
    lea ecx, [r12+32*U]
    mov r8d, r14d
    inv put_wrap, [rbp+v3], [rbp+v2]
    mov rax, [rbp+v5]
    mov rdi, [rax]
    mov r9, [rax+8]
    mov esi, [r9]
    lea edx, [rbx-17*U]
    add edx, [set_w]
    sub edx, r13d
    lea ecx, [r15+11*U]
    sar ecx, 1
    add ecx, r12d
    mov r8d, offset do_choice
    call segmented
    lea eax, [r15+53*U]
    add eax, r12d
    done

# ---- notices ----
# In the corner, the newest at the bottom
fn draw_notices, 8
    mov r13d, [in_y]
    add r13d, [in_h]
    sub r13d, 48*U                  # where the next one ends
    mov ebx, [notice_count]
1:  dec ebx
    js 9f
    imul r12d, ebx, N_BYTES
    add r12, offset notices
    # how high it is: 14 and the edge around it
    style 13*U, SEMIBOLD, P_TEXT
    mov dword ptr [dry], 1
    mov r8d, 234*U                  # 340 without 30 around it, the icon, the button and what is between them
    inv put_wrap, [r12+N_TITLE], [r12+N_TITLE+8], 0, 0
    mov [rbp+v0], eax
    mov r14d, eax
    cmp qword ptr [r12+N_TEXT+8], 0
    je 2f
    style 12*U, REGULAR, P_TEXT2
    line_height 17*U
    mov r8d, 234*U
    inv put_wrap, [r12+N_TEXT], [r12+N_TEXT+8], 0, 0
    line_height 19*U
    lea r14d, [r14+rax+4*U]
2:  mov [rbp+v1], r14d
    mov dword ptr [dry], 0
    cmp qword ptr [r12+N_TRASH], 0
    je 3f
    add r14d, 38*U                  # 4, 6 and the button
3:  mov eax, 24*U
    cmp r14d, eax
    cmovl r14d, eax
    add r14d, 30*U
    sub r13d, r14d
    mov r15d, [in_x]
    add r15d, [in_w]
    sub r15d, 360*U
    at r15d, r13d, 340*U, r14d
    mov edi, offset do_nothing
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    xor r8d, r8d
    call zone
    mov edi, 0x66000000
    mov esi, PANEL_RADIUS
    mov edx, 28*U
    mov ecx, 10*U
    call box_shadow
    fill P_CARD, PANEL_RADIUS
    edge P_BORDER, PANEL_RADIUS
    mov edi, I_CHECK
    mov r8d, [pal+P_ACCENT]
    cmp qword ptr [r12+N_FAILED], 0
    je 4f
    mov edi, I_ALERT
    mov r8d, [pal+P_WARN]
4:  lea esi, [r15+15*U]
    lea edx, [r13+16*U]
    mov ecx, 16*U
    call icon
    style 13*U, SEMIBOLD, P_TEXT
    lea edx, [r15+43*U]
    lea ecx, [r13+15*U]
    mov r8d, 234*U
    inv put_wrap, [r12+N_TITLE], [r12+N_TITLE+8]
    cmp qword ptr [r12+N_TEXT+8], 0
    je 5f
    style 12*U, REGULAR, P_TEXT2
    line_height 17*U
    lea edx, [r15+43*U]
    lea ecx, [r13+19*U]
    add ecx, [rbp+v0]
    mov r8d, 234*U
    inv put_wrap, [r12+N_TEXT], [r12+N_TEXT+8]
    line_height 19*U
5:  cmp qword ptr [r12+N_TRASH], 0
    je 6f
    mov dword ptr [ts_size], 12*U
    lit rdi, rsi, "Open Trash"
    call button_width
    sub eax, 8*U
    lea ecx, [r13+25*U]
    add ecx, [rbp+v1]
    lea edx, [r15+43*U]
    mov esi, eax
    at edx, ecx, esi, 28*U
    lit rdi, rsi, "Open Trash"
    mov edx, PLAIN
    mov ecx, offset do_open_trash
    mov r8, [r12+N_ID]
    call button
6:  lea eax, [r15+301*U]
    lea ecx, [r13+15*U]
    at eax, ecx, 24*U, 24*U
    mov edi, offset do_dismiss
    mov rsi, [r12+N_ID]
    mov edx, I_X
    lit rcx, r8, "Dismiss"
    mov r9d, 16*U
    call icon_button
    sub r13d, 8*U
    jmp 1b
9:  done

# ---- the words under the pointer ----
.section .bss
.balign 16
.globl tip_text, tip_on, tip_x, tip_y
tip_text: .skip 16
tip_on: .skip 8                     # they are shown
tip_x: .skip 4                      # where the pointer was then, in units
tip_y: .skip 4
fn draw_tip
    cmp qword ptr [tip_on], 0
    je 9f
    cmp qword ptr [tip_text+8], 0
    je 9f
    mov edx, [tip_x]
    mov ecx, [tip_y]
    mov r8d, [win_w]
    mov r9d, [win_h]
    inv tooltip, [tip_text], [tip_text+8]
9:  done
