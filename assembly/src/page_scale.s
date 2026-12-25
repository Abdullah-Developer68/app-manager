# The display scale of applications: the page with those that have one of their own, and the choices.
.include "macros.inc"
.include "ui.inc"

.section .bss
.balign 8
.globl settles
settles: .skip 8                    # until when (see `ticks`) the desktop has not noticed a changed scale, 0: it has

strs percent_words, "As screen", "100 %", "125 %", "150 %", "175 %", "200 %"
strs percent_short, "100", "125", "150", "175", "200"
strs reach_words, "Only this app", "Whole screen"

# eax: percent → eax: its place in percent_words
leaf percent_place
    test eax, eax
    jz 1f
    sub eax, 75
    xor edx, edx
    mov ecx, 25
    div ecx
1:  ret

# ---- the page ----
fn scaled_head
    call head_line
    mov edx, [page]
    add edx, 18*U
    lit rdi, rsi, "Name"
    call head_word
    mov r12d, [page]
    add r12d, [page+8]
    sub r12d, 282*U
    mov edx, r12d
    lit rdi, rsi, "Scale in %"
    call head_word
    cmp qword ptr [wide], 0
    je 9f
    lea edx, [r12-112*U]
    lit rdi, rsi, "Changes"
    call head_word
9:  done
# edi: place in the list, esi, edx, ecx: x, y, w
fn scaled_row, 4
    mov eax, edi
    mov rbx, [rows+rax*8]
    mov r12d, esi
    mov r13d, edx
    lea r14d, [r12+rcx-10*U]
    mov rdi, rbx
    call row_begin
    lea eax, [r14-32*U]
    lea ecx, [r13+5*U]
    at eax, ecx, 32*U, 32*U
    mov edi, offset do_unscale
    mov rsi, rbx
    mov edx, I_X
    lit rcx, r8, "Same as the screen again"
    mov r9d, 16*U
    call icon_button
    sub r14d, 272*U
    mov eax, [rbx+APP_PERCENT]
    call percent_place
    lea esi, [rax-1]
    mov edi, offset percent_short
    mov edx, r14d
    lea ecx, [r13+4*U]
    mov r8d, offset do_percent
    mov r9, 1
    shl r9, 48                      # (these choices begin with the second)
    add r9, rbx
    call segmented
    cmp qword ptr [wide], 0
    je 5f
    sub r14d, 112*U
    mov rax, [rbx+APP_REACH]
    shl eax, 4
    mov r15, [reach_words+rax]
    mov rax, [reach_words+rax+8]
    mov [rbp+v0], rax
    mov dword ptr [ts_size], 12*U
    mov dword ptr [ts_font], REGULAR
    inv text_width, r15, [rbp+v0]
    add eax, 16*U
    lea ecx, [r13+7*U]
    lea edx, [r14-8*U]
    mov esi, eax
    at edx, ecx, esi, 28*U
    mov edi, offset do_turn
    mov rsi, rbx
    mov edx, Z_TAB|C_HAND<<8
    lit rcx, r8, "Switch between only this app and the whole screen"
    call zone
    mov [rbp+v1], eax
    test eax, FOCUSED
    jz 1f
    mov esi, RADIUS
    call box_ring
1:  style 12*U, REGULAR, P_TEXT2
    test dword ptr [rbp+v1], HOT
    jz 2f
    fill P_HOVER, RADIUS
    mov eax, [pal+P_TEXT]
    mov [ts_color], eax
2:  mov edx, r14d
    lea ecx, [r13+11*U+U/2]
    inv put, r15, [rbp+v0]
5:  lea esi, [r12+56*U]
    lea ecx, [r14-12*U]
    sub ecx, esi
    mov rdi, rbx
    mov edx, r13d
    call row_name
    done

# From when on a choice counts → rax, rdx. (The two texts are about as long, so that nothing jumps.)
leaf when_it_counts
    cmp qword ptr [settles], 0
    jne 1f
    lit rax, rdx, "It counts from the next start. If the app is open, close it first."
    ret
1:  lit rax, rdx, "One moment, the desktop is taking this over…"
    ret
# Its picture. edi: x, esi: y
leaf counts_icon
    mov edx, esi
    mov esi, edi
    mov ecx, 14*U
    cmp qword ptr [settles], 0
    jne 1f
    mov edi, I_INFO
    mov r8d, [pal+P_TEXT3]
    jmp icon
1:  mov r8d, [pal+P_TEXT2]
    jmp spinner
