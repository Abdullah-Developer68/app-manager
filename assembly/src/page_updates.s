# Everything about new versions that is shown: the page with all updates, the part of the details about one application, and the words.
.include "macros.inc"
.include "ui.inc"

.section .bss
.balign 8
.globl restart
restart: .skip 8                    # the computer has to be started again for an update to count

# ---- words ----
# rdi, rsi: `1:3.0.20-3` → rax, rdx: without what stands before the colon: it only tells apt how to compare
fn without_epoch
    mov rbx, rdi
    mov r12, rsi
    inv find_byte, rbx, r12, ':'
    cmp rax, -1
    je 9f
    mov r13, rax
    test r13, r13
    jz 9f
    inv parse_num, rbx, r13
    jno 9f
    lea rax, [rbx+r13+1]
    mov rdx, r12
    sub rdx, r13
    dec rdx
    done
9:  mov rax, rbx
    mov rdx, r12
    done
# rdi: offer: adds `3.0.20-3 → 3.0.21-1` to the text begun
fn sb_versions
    mov rbx, rdi
    inv without_epoch, [rbx+OFF_OLD], [rbx+OFF_OLD+8]
    mov r12, rax
    mov r13, rdx
    inv without_epoch, [rbx+OFF_NEW], [rbx+OFF_NEW+8]
    mov r14, rax
    mov r15, rdx
    test r15, r15
    jnz 1f
    say_ "Newer build"
    done
1:  test r13, r13
    jz 3f
    inv str_eq, r12, r13, r14, r15
    jno 2f
    inv sb_str, r14, r15
    say_ ", newer build"
    done
2:  inv sb_str, r12, r13
    say_ " → "
3:  inv sb_str, r14, r15
    done
# `30.2.3+dfsg-3~bpo24.04.1` is version 30.2.3 of the program. rdi, rsi → rax, rdx
fn program_version
    call without_epoch
    mov rbx, rax
    mov r12, rdx
    inv find_last, rbx, r12, '-'
    cmp rax, -1
    cmovne r12, rax
    xor ecx, ecx
1:  cmp rcx, r12
    jae 2f
    cmp byte ptr [rbx+rcx], '+'
    je 2f
    cmp byte ptr [rbx+rcx], '~'
    je 2f
    inc rcx
    jmp 1b
2:  mov rax, rbx
    mov rdx, rcx
    done
# The same for a row, where there is little room: `3.0.20 → 3.0.21`, or the whole new version when only the packaging has changed
fn sb_versions_short
    mov rbx, rdi
    cmp qword ptr [rbx+OFF_SOURCE], DEBIAN
    jne 8f
    inv program_version, [rbx+OFF_OLD], [rbx+OFF_OLD+8]
    mov r12, rax
    mov r13, rdx
    inv program_version, [rbx+OFF_NEW], [rbx+OFF_NEW+8]
    mov r14, rax
    mov r15, rdx
    test r13, r13
    jz 5f
    test r15, r15
    jz 5f
    inv str_eq, r12, r13, r14, r15
    jyes 5f
    inv sb_str, r12, r13
    say_ " → "
    inv sb_str, r14, r15
    done
5:  inv without_epoch, [rbx+OFF_NEW], [rbx+OFF_NEW+8]
    inv sb_str, rax, rdx
    done
8:  inv sb_versions, rbx
    done
# What has to be fetched for it. Nothing, when it lies on the disk already. rdi: offer
leaf sb_fetched
    mov rdi, [rdi+OFF_DOWNLOAD]
    test rdi, rdi
    jg sb_size
    jz 1f
    lit rdi, rsi, "–"
    jmp sb_str
1:  lit rdi, rsi, "Ready"
    jmp sb_str
# rdi: when: adds `3 min ago` in the middle of a sentence
fn sb_when_low
    mov rbx, rdi
    mov r12, [sb_at]
    inv sb_when, rbx
    cmp byte ptr [r12], 'A'
    jb 1f
    cmp byte ptr [r12], 'Z'
    ja 1f
    or byte ptr [r12], 32
1:  done

# ---- what there is ----
# → rax: how many updates there are, applications and parts
fn offers_count
    mov edi, F_UPDATES
    call filter_count
    mov rcx, [parts]
    test rcx, rcx
    jz 1f
    add rax, [rcx+VEC_LEN]
1:  done
# rdi: application → yes if it can be updated by a click now
fn can_update
    mov rbx, rdi
    cmp qword ptr [rbx+APP_UPDATE], 0
    je 9f
    call work_for
    test rax, rax
    jnz 9f
    mov edi, W_ALL
    call work_of_kind
    test rax, rax
    jnz 9f
    yes
9:  no
# When all sources were last asked. → rax: the time of the oldest answer, or -1 if one is missing
leaf checked_at
    mov rax, -1
    cmp qword ptr [checks+CHK_KNOWN], 0
    je 9f
    cmp qword ptr [checks+CHK_BYTES+CHK_KNOWN], 0
    je 9f
    cmp qword ptr [checks+2*CHK_BYTES+CHK_KNOWN], 0
    je 9f
    mov rax, [checks+CHK_AT]
    cmp rax, [checks+CHK_BYTES+CHK_AT]
    cmova rax, [checks+CHK_BYTES+CHK_AT]
    cmp rax, [checks+2*CHK_BYTES+CHK_AT]
    cmova rax, [checks+2*CHK_BYTES+CHK_AT]
9:  ret

# `12 updates · 340 MB to download · checked 5 min ago`, for the line at the bottom: adds it to the text begun
fn updates_in_short
    xor r12d, r12d                  # bytes
    xor ebx, ebx
1:  cmp rbx, [row_count]
    jae 2f
    mov rax, [rows+rbx*8]
    mov rax, [rax+APP_UPDATE]
    call 8f
    inc rbx
    jmp 1b
2:  xor ebx, ebx
3:  cmp rbx, [part_count]
    jae 4f
    mov rax, [part_rows+rbx*8]
    call 8f
    inc rbx
    jmp 3b
4:  mov rbx, [row_count]
    add rbx, [part_count]
    inv sb_num, rbx
    say_ " update"
    cmp rbx, 1
    je 5f
    mov dil, 's'
    call sb_char
5:  test r12, r12
    jz 6f
    say_ " · "
    inv sb_size, r12
    say_ " to download"
6:  call asking_any
    test rax, rax
    jz 7f
    say_ " · looking for more"
    done
7:  call checked_at
    cmp rax, -1
    je 9f
    mov rbx, rax
    say_ " · checked "
    inv sb_when_low, rbx
9:  done
8:  test rax, rax
    jz 81f
    mov rax, [rax+OFF_DOWNLOAD]
    test rax, rax
    js 81f
    add r12, rax
81: ret

# For the page when there is nothing on it → rdi, rsi: title, rdx, rcx: text, eax: icon, or -1 for something that turns
fn no_updates
    call asking_any
    test rax, rax
    jnz 1f
    mov rax, [checks+CHK_KNOWN]
    or rax, [checks+CHK_BYTES+CHK_KNOWN]
    or rax, [checks+2*CHK_BYTES+CHK_KNOWN]
    jnz 2f
1:  lit rdi, rsi, "Looking for updates"
    lit rdx, rcx, "Debian packages, Flatpak and Snap are being asked. This takes a few seconds."
    mov eax, -1
    done
2:  mov ebx, offset checks
3:  cmp qword ptr [rbx+CHK_PROBLEM+8], 0
    jne 5f
    add rbx, CHK_BYTES
    cmp rbx, offset checks+3*CHK_BYTES
    jb 3b
    xor r12d, r12d
    xor r13d, r13d
    call checked_at
    cmp rax, -1
    je 4f
    mov r14, rax
    call sb_begin
    say_ "Checked "
    inv sb_when_low, r14
    mov dil, '.'
    call sb_char
    call sb_end
    mov r12, rax
    mov r13, rdx
4:  lit rdi, rsi, "Everything is up to date"
    mov rdx, r12
    mov rcx, r13
    mov eax, I_CHECKED
    done
5:  lit rdi, rsi, "Could not look for all updates"
    mov rdx, [rbx+CHK_PROBLEM]
    mov rcx, [rbx+CHK_PROBLEM+8]
    mov eax, I_ALERT
    done

# ---- the page ----
# A title in the head of a page. edx: x, below 0 when it stands left of that; rdi, rsi: words
leaf head_word
    push rdi
    style 12*U, REGULAR, P_TEXT2
    pop rdi
    mov ecx, [page+4]
    add ecx, 6*U
    test edx, edx
    jns put
    neg edx
    jmp put_right

fn updates_head
    call head_line
    mov edx, [page]
    add edx, 18*U
    lit rdi, rsi, "Name"
    call head_word
    mov r12d, [page]
    add r12d, [page+8]
    sub r12d, 108*U
    mov edx, r12d
    neg edx
    lit rdi, rsi, "Download"
    call head_word
    cmp qword ptr [wide], 0
    je 9f
    lea edx, [r12-156*U]
    lit rdi, rsi, "From"
    call head_word
9:  done

# edi: place in the list, esi, edx, ecx: x, y, w. Applications first, then what belongs to none
fn update_row, 8
    mov eax, edi
    mov r12d, esi
    mov r13d, edx
    mov [rbp+v0], ecx
    sub rax, [row_count]
    jb 1f
    jz 5f
    mov rbx, [part_rows+rax*8-8]
    jmp 6f
1:  mov eax, edi
    mov rbx, [rows+rax*8]
    mov rdi, rbx
    call row_begin
    mov rdi, rbx
    call work_for
    mov r15, rax
    lea r14d, [r12-10*U]
    add r14d, [rbp+v0]
    test r15, r15
    jz 2f
    lea esi, [r14-47*U-U/2]
    lea edx, [r13+13*U+U/2]
    mov ecx, 15*U
    mov r8d, [pal+P_TEXT2]
    call spinner
    jmp 3f
2:  lea eax, [r14-80*U]
    lea ecx, [r13+7*U]
    at eax, ecx, 80*U, 28*U
    mov dword ptr [ts_size], 12*U
    mov rdi, rbx
    call can_update
    mov edx, OFF
    mov eax, PLAIN
    cmovnz edx, eax
    lit rdi, rsi, "Update"
    mov ecx, offset do_update
    mov r8, rbx
    call button
3:  mov rdi, [rbx+APP_UPDATE]
    test rdi, rdi
    jz 9f
    call 90f
    # the name, and what it becomes
    lea r8d, [r14-12*U]
    lea esi, [r12+56*U]
    sub r8d, esi
    mov [rbp+v1], r8d
    imul eax, r8d, 65
    xor edx, edx
    mov ecx, 100
    div ecx
    mov ecx, eax
    mov rdi, rbx
    mov edx, r13d
    call row_name
    lea r14d, [r12+66*U]
    add r14d, eax                   # where the rest begins
    test r15, r15
    jz 4f
    mov rdi, r15
    call work_step
    jmp 41f
4:  call sb_begin
    mov rdi, [rbx+APP_UPDATE]
    call sb_versions_short
    call sb_peek
41: mov rdi, rax
    mov rsi, rdx
    mov edx, r14d
    mov ecx, r13d
    lea r8d, [r12+56*U]
    add r8d, [rbp+v1]
    sub r8d, r14d
    call row_aside
9:  done

5:  # the line above the parts
    style 11*U, SEMIBOLD, P_TEXT2
    lea edx, [r12+18*U]
    lea ecx, [r13+15*U]
    lit rdi, rsi, "System and shared parts"
    call put
    lea r14d, [r12+rax+28*U]
    style 11*U, REGULAR, P_TEXT3
    mov edx, r14d
    lea ecx, [r13+15*U]
    mov r8d, r12d
    add r8d, [rbp+v0]
    sub r8d, 18*U
    sub r8d, r14d
    lit rdi, rsi, "They come with “Update everything”"
    call put_cut
    done
6:  # one of the parts
    mov rax, [rbx+OFF_SOURCE]
    mov edi, [source_icons+rax*4]
    lea esi, [r12+23*U]
    lea edx, [r13+13*U]
    mov ecx, 16*U
    mov r8d, [pal+P_TEXT3]
    call icon
    lea r14d, [r12-10*U]
    add r14d, [rbp+v0]
    mov rdi, rbx
    call 90f
    lea r8d, [r14-12*U]
    lea r15d, [r12+56*U]
    sub r8d, r15d
    mov [rbp+v1], r8d
    imul eax, r8d, 65
    xor edx, edx
    mov ecx, 100
    div ecx
    mov r14d, eax
    style 13*U, MEDIUM, P_TEXT
    mov r8d, r14d
    mov edx, r15d
    lea ecx, [r13+11*U+U/2]
    inv put_cut, [rbx+OFF_NAME], [rbx+OFF_NAME+8]
    lea r14d, [r15+rax+10*U]
    call sb_begin
    inv sb_versions_short, rbx
    call sb_peek
    jmp 41b
90: # its download and where it is from. rdi: offer, r14d: where its cells end → r14d: where they begin
    sub rsp, 24
    mov [rsp], rdi
    call sb_begin
    mov rdi, [rsp]
    call sb_fetched
    call sb_peek
    sub r14d, 98*U
    mov rdi, rax
    mov rsi, rdx
    mov edx, r14d
    neg edx
    mov ecx, r13d
    call row_cell
    sub r14d, 76*U
    cmp qword ptr [wide], 0
    je 91f
    sub r14d, 80*U
    mov rax, [rsp]
    mov rax, [rax+OFF_SOURCE]
    shl eax, 4
    mov edx, r14d
    mov ecx, r13d
    inv row_cell, [source_names+rax], [source_names+rax+8]
91: add rsp, 24
    ret
