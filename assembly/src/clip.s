# The clipboard, and coming back to the front.
.include "macros.inc"
.include "wl.inc"

.set MOST_PASTED, 4000

.section .bss
.balign 8
.globl paste_fd
device: .skip 8
offer: .skip 8                      # what is on the clipboard, if it is text
offer_kind: .skip 8                 # which of the kinds below it can be had as, from 1; 0: none
offer_new: .skip 8                  # one that is being described
offer_new_kind: .skip 8
our_source: .skip 8                 # what was copied here
our_text: .skip 16
paste_fd: .skip 8                   # text is coming through here, 0: none
paste_len: .skip 8
paste_text: .skip MOST_PASTED+8
.section .rodata
strs kinds, "text/plain;charset=utf-8", "UTF8_STRING", "text/plain"

fn clip_begin
    cmp dword ptr [w_data], 0
    je 9f
    cmp dword ptr [w_seat], 0
    je 9f
    inv wl_new, "offset device_says", 0
    mov [device], eax
    req [w_data], 1, eax, [w_seat]
9:  done

fn device_says
    test esi, esi
    jz 1f
    cmp esi, 5
    je 2f
    cmp esi, 1
    jne 9f
    # something is dragged over the window: nothing here takes it
    mov ebx, [rdx+16]
    test ebx, ebx
    jz 9f
    jmp 9f
1:  # something new: next it says what it is
    mov eax, [rdx]
    mov [offer_new], eax
    mov qword ptr [offer_new_kind], 0
    inv wl_listen, rax, "offset offer_says", 0
    jmp 9f
2:  # that is on the clipboard now
    mov ebx, [rdx]
    mov eax, [offer]
    test eax, eax
    jz 3f
    inv wl_listen, rax, "offset wl_nobody", 0
    req [offer], 2
3:  mov [offer], ebx
    mov qword ptr [offer_kind], 0
    cmp ebx, [offer_new]
    jne 9f
    mov rax, [offer_new_kind]
    mov [offer_kind], rax
9:  done
fn offer_says
    test esi, esi
    jnz 9f
    cmp ecx, [offer_new]
    jne 9f
    mov r12d, [rdx]
    dec r12d
    lea r13, [rdx+4]
    xor ebx, ebx
1:  mov eax, ebx
    shl eax, 4
    mov rdx, [kinds+rax]
    test rdx, rdx
    jz 9f
    inc ebx
    inv str_eq, r13, r12, , [kinds+rax+8]
    jno 1b
    # the first of them is the best
    mov rax, [offer_new_kind]
    test rax, rax
    jz 2f
    cmp rax, rbx
    jbe 9f
2:  mov [offer_new_kind], rbx
9:  done

# ---- pasting ----
# Asks for the text; it comes when whoever has it is ready
fn clip_paste, 1
    cmp dword ptr [offer], 0
    je 9f
    cmp qword ptr [offer_kind], 0
    je 9f
    cmp qword ptr [paste_fd], 0
    jne 9f
    lea rdi, [rbp+v0]
    mov esi, 0x80000
    call pipe2
    js 9f
    mov ebx, [offer_kind]
    dec ebx
    shl ebx, 4
    req_begin [offer], 1
    mov rdi, [kinds+rbx]
    mov rsi, [kinds+rbx+8]
    call wl_text
    req_end
    mov edi, [rbp+v0+4]
    call wl_flush
    mov edi, [rbp+v0+4]
    call sys_close
    mov eax, [rbp+v0]
    mov [paste_fd], rax
    mov qword ptr [paste_len], 0
9:  done
# Some of it is there
fn paste_reads
    mov rax, [paste_len]
    lea rsi, [paste_text+rax]
    mov edx, MOST_PASTED
    sub edx, eax
    jz 1f
    inv sys_read, [paste_fd]
    cmp rax, -4
    je 9f
    test rax, rax
    jle 1f
    add [paste_len], rax
    done
1:  inv sys_close, [paste_fd]
    mov qword ptr [paste_fd], 0
    # (not in the middle of a letter)
    mov rsi, [paste_len]
2:  test rsi, rsi
    jz 9f
    cmp rsi, MOST_PASTED
    jb 3f
    dec rsi
    mov al, [paste_text+rsi]
    and al, 0xc0
    cmp al, 0x80
    je 2b
3:  cmp qword ptr [focus], offset do_field
    jne 9f
    inv field_type, "offset paste_text"
9:  done

# ---- copying ----
# rdi, rsi: text
fn clip_copy
    mov r12, rdi
    mov r13, rsi
    cmp dword ptr [device], 0
    je 9f
    cmp dword ptr [our_source], 0
    je 1f
    call source_drop
1:  inv dup, r12, r13
    ststr our_text, rax, rdx
    inv wl_new, "offset source_says", 0
    mov [our_source], eax
    req [w_data], 0, eax
    xor ebx, ebx
2:  mov rdi, [kinds+rbx]
    test rdi, rdi
    jz 3f
    req_begin [our_source], 0
    mov rdi, [kinds+rbx]
    mov rsi, [kinds+rbx+8]
    call wl_text
    req_end
    add ebx, 16
    jmp 2b
3:  req [device], 1, [our_source], [input_serial]
9:  done
fn source_drop
    inv wl_listen, "[our_source]", "offset source_gone", 0
    req [our_source], 1
    mov dword ptr [our_source], 0
    done
fn source_says
    cmp esi, 1
    je 1f
    cmp esi, 2
    jne 9f
    # somebody else has copied something
    cmp ecx, [our_source]
    jne 9f
    call source_drop
    jmp 9f
1:  call wl_take_fd
    mov ebx, eax
    cmp ebx, -1
    je 9f
    inv write_all, rbx, [our_text], [our_text+8]
    mov edi, ebx
    call sys_close
9:  done
# (what is still on its way to it brings a descriptor)
fn source_gone
    cmp esi, 1
    jne 9f
    call wl_take_fd
    mov edi, eax
    cmp edi, -1
    je 9f
    call sys_close
9:  done

# ---- to the front ----
.section .rodata
a_token: .asciz "XDG_ACTIVATION_TOKEN"
# When it was started from a menu: that gave it a token, which lets the window come up in front
fn come_up
    cmp dword ptr [w_activation], 0
    je 9f
    mov edi, offset a_token
    call getenv
    test rdx, rdx
    jz 9f
    cmp rdx, 1000
    ja 9f
    mov rbx, rax
    mov r12, rdx
    call come_with
9:  done
# rbx, r12: the token
leaf come_with
    sub rsp, 8
    req_begin [w_activation], 2
    mov rdi, rbx
    mov rsi, r12
    call wl_text
    mov edi, [surface]
    call wl_num
    req_end
    add rsp, 8
    ret
# Something went wrong while the window was put away: it asks to be shown again
fn window_back
    cmp dword ptr [w_activation], 0
    je 9f
    inv wl_new, "offset token_says", 0
    mov ebx, eax
    req [w_activation], 1, ebx
    cmp dword ptr [w_seat], 0
    je 1f
    req ebx, 0, [input_serial], [w_seat]
1:  req ebx, 2, [surface]
    req ebx, 3
9:  done
fn token_says
    test esi, esi
    jnz 9f
    mov r13d, ecx
    mov r12d, [rdx]
    dec r12d
    lea rbx, [rdx+4]
    call come_with
    req r13d, 4
9:  done
