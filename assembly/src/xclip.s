# Copying and pasting between programs of X and those of the desktop: the clipboard, and what is marked with the mouse. Nobody waits for a
# program that is slow to give or to take: everything goes on piece by piece, whenever somebody is ready.
.include "macros.inc"
.include "layer.inc"

.set MIMES, 64                      # kinds of data a copy can be had as
.set NAMES_ROOM, 8192
.set L_COUNT, 0
.set L_USED, 4                      # bytes of names
.set L_LIST, 16                     # for each kind: its number at X, where its name is and how long it is
.set L_NAMES, L_LIST+MIMES*16
.set L_BYTES, L_NAMES+NAMES_ROOM

.set PIECE, 98304                   # what goes at a time
.set PATIENCE, 10000                # ms somebody may do nothing

# the clipboard, and the other one
.set C_ATOM, 0
.set C_KINDS, 4                     # the property lists of kinds come in
.set C_DATA, 8                      # and that for data
.set C_MARKED, 12                   # 1: what is marked with the mouse
.set C_DEVICE, 16
.set C_WHO, 20                      # who has something: X_HAS, DESK_HAS or nobody
.set C_TIME, 24                     # since when, as X counts
.set C_SOURCE, 28                   # what we offer to the desktop
.set C_NEW, 32                      # an offer that is being described
.set C_OFFER, 36                    # the one that counts
.set C_DRAG, 40                     # one that hangs at the pointer
.set C_UNANSWERED, 44               # how many of our own copies the desktop has not seen yet: what it says until then is about before
.set C_FRESH, 48                    # X has to hear of an offer
.set C_TRIES, 52
.set C_LISTED, 56                   # which answer that list was for
.set C_LIST, 64
.set C_NEWLIST, C_LIST+L_BYTES
# what the desktop asked for: one after another
.set WAITING, 16
.set T_COUNT, C_NEWLIST+L_BYTES
.set T_STATE, T_COUNT+4             # 0: nothing, 1: the program was asked, 2: a piece is on its way, 3: the next one is to come
.set T_INCR, T_COUNT+8              # it comes in several
.set T_READY, T_COUNT+12            # the next one is there already
.set T_AT, T_COUNT+16
.set T_LEN, T_COUNT+20
.set T_OFFSET, T_COUNT+24           # how much of the property has been read, in fours
.set T_MORE, T_COUNT+28             # how many bytes are left there
.set T_UNTIL, T_COUNT+32
.set T_QUEUE, T_COUNT+40            # for each: where it is written to, and the kind
.set T_PIECE, T_QUEUE+WAITING*8
.set C_BYTES, T_PIECE+PIECE
.set X_HAS, 1
.set DESK_HAS, 2

# what programs of X asked for: several at a time
.set GETS, 8
.set I_USED, 0
.set I_FD, 4
.set I_WINDOW, 8
.set I_PROP, 12
.set I_KIND, 16
.set I_TIME, 20
.set I_WHICH, 24
.set I_LEN, 28
.set I_END, 32                      # there is no more
.set I_INCR, 36                     # it goes in several pieces
.set I_ASKED, 40                    # and the next one is wanted
.set I_OURS, 44                     # one whose changes we listen to for this only
.set I_UNTIL, 48
.set I_PIECE, 64
.set I_BYTES, I_PIECE+PIECE

.section .bss
.balign 64
clips: .skip 2*C_BYTES
gets: .skip GETS*I_BYTES
t_list: .skip L_BYTES
t_kinds: .skip MIMES*4
clip_window: .skip 8                # where data for the desktop arrives
polled: .skip 16*8                  # who the descriptors that are waited for belong to
.section .rodata
strs mime_text, "text/plain;charset=utf-8", "UTF8_STRING"

fn clips_begin
    call window_blank
    mov [clip_window], eax
    xr 2, 0, [clip_window], 0x800, 0x400000
    mov ebx, offset clips
    mov eax, [atoms+ACLIPBOARD]
    mov [rbx+C_ATOM], eax
    mov eax, [atoms+A_clipboard_targets]
    mov [rbx+C_KINDS], eax
    mov eax, [atoms+A_clipboard_data]
    mov [rbx+C_DATA], eax
    mov dword ptr [rbx+C_BYTES+C_ATOM], X_PRIMARY
    mov eax, [atoms+A_primary_targets]
    mov [rbx+C_BYTES+C_KINDS], eax
    mov eax, [atoms+A_primary_data]
    mov [rbx+C_BYTES+C_DATA], eax
    mov dword ptr [rbx+C_BYTES+C_MARKED], 1
    cmp dword ptr [op_fixes], 0
    je 9f
    xr [op_fixes], 2, [wm_window], [atoms+ACLIPBOARD], 7
    xr [op_fixes], 2, [wm_window], X_PRIMARY, 7
    xr [op_fixes], 2, [wm_window], [atoms+A_XSETTINGS_S0], 6
9:  done

# ---- lists of kinds ----
# rdi: list, rsi, rdx: name, ecx: its number at X
fn list_add
    mov eax, [rdi+L_COUNT]
    cmp eax, MIMES
    jae 9f
    mov r8d, [rdi+L_USED]
    lea r9, [r8+rdx]
    cmp r9, NAMES_ROOM
    ja 9f
    inc dword ptr [rdi+L_COUNT]
    mov [rdi+L_USED], r9d
    shl eax, 4
    lea rax, [rdi+rax+L_LIST]
    mov [rax], ecx
    lea r10, [r8+L_NAMES]           # (from the beginning of the list, so that it can be copied)
    mov [rax+4], r10d
    mov [rax+8], edx
    lea rdi, [rdi+r10]
    mov ecx, edx
    rep movsb
9:  done
# rdi: list, rsi, rdx: name → rax: its place there, or 0
fn list_find
    mov r12, rsi
    mov r13, rdx
    mov r14, rdi
    lea rbx, [rdi+L_LIST]
    mov r15d, [rdi+L_COUNT]
1:  dec r15d
    js 8f
    mov edi, [rbx+4]
    add rdi, r14
    mov esi, [rbx+8]
    inv str_eq, , , r12, r13
    jyes 2f
    add rbx, 16
    jmp 1b
2:  mov rax, rbx
    test rax, rax
    done
8:  no
# rdi: where to, rsi: a list
leaf list_copy
    mov ecx, L_BYTES/8
    rep movsq
    ret
leaf list_empty
    mov qword ptr [rdi+L_COUNT], 0
    ret

# ---- what the desktop says ----
# When it is known who sits here
fn clip_devices
    cmp dword ptr [x_seat], 0
    je 9f
    mov ebx, offset clips
    cmp dword ptr [w_data], 0
    je 1f
    cmp dword ptr [rbx+C_DEVICE], 0
    jne 1f
    inv wl_new, "offset desk_offers", rbx
    mov [rbx+C_DEVICE], eax
    req [w_data], 1, eax, [x_seat]
1:  add rbx, C_BYTES
    cmp dword ptr [w_primary], 0
    je 9f
    cmp dword ptr [rbx+C_DEVICE], 0
    jne 9f
    inv wl_new, "offset desk_offers", rbx
    mov [rbx+C_DEVICE], eax
    req [w_primary], 1, eax, [x_seat]
9:  done
# rdi: the clipboard it is about, esi: what happened, rdx: more about it
fn desk_offers
    mov rbx, rdi
    test esi, esi
    jz 1f
    cmp dword ptr [rbx+C_MARKED], 0
    jne 2f
    cmp esi, 5
    je 2f
    cmp esi, 1
    je 6f
    cmp esi, 3
    jne 7f
    done
1:  # something new: next it says what it is
    mov r12d, [rdx]
    inv offer_drop, [rbx+C_NEW]
    mov [rbx+C_NEW], r12d
    lea rdi, [rbx+C_NEWLIST]
    call list_empty
    inv wl_listen, r12, "offset offer_tells", rbx
    done
2:  # that is what was copied
    mov r12d, [rdx]
    cmp dword ptr [rbx+C_UNANSWERED], 0
    jne 5f
    test r12d, r12d
    jz 3f
    cmp r12d, [rbx+C_NEW]
    jne 5f
    # (we are told of our own copies as well)
    call own_mark
    lea rdi, [rbx+C_NEWLIST]
    mov rsi, rax
    call list_find
    jyes 5f
3:  inv offer_drop, [rbx+C_OFFER]
    mov [rbx+C_OFFER], r12d
    mov dword ptr [rbx+C_NEW], 0
    mov dword ptr [rbx+C_FRESH], 1
    test r12d, r12d
    jnz 4f
    cmp dword ptr [rbx+C_WHO], DESK_HAS
    je 4f
    mov dword ptr [rbx+C_FRESH], 0
    done
4:  mov dword ptr [rbx+C_WHO], 0
    lea rdi, [rbx+C_LIST]
    lea rsi, [rbx+C_NEWLIST]
    call list_copy
    done
5:  inv offer_drop, r12
    cmp r12d, [rbx+C_NEW]
    jne 9f
    mov dword ptr [rbx+C_NEW], 0
9:  done
6:  # something is dragged over a window: no program of X hears of that
    mov eax, [rdx+16]
    mov [rbx+C_DRAG], eax
    cmp eax, [rbx+C_NEW]
    jne 9b
    mov dword ptr [rbx+C_NEW], 0
    done
7:  inv offer_drop, [rbx+C_DRAG]
    mov dword ptr [rbx+C_DRAG], 0
    done
# rbx: clipboard, edi: an offer that is not needed any more, or 0
fn offer_drop
    mov r12d, edi
    test r12d, r12d
    jz 9f
    inv wl_listen, r12, "offset wl_nobody", 0
    cmp dword ptr [rbx+C_MARKED], 0
    jne 1f
    req r12d, 2
    done
1:  req r12d, 1
9:  done
fn offer_tells
    test esi, esi
    jnz 9f
    cmp ecx, [rdi+C_NEW]
    jne 9f
    lea rdi, [rdi+C_NEWLIST]
    mov eax, [rdx]
    lea rsi, [rdx+4]
    lea edx, [rax-1]
    xor ecx, ecx
    call list_add
9:  done
# rdi: the clipboard, esi: what happened to something we offer, rdx: more about it, ecx: which
fn source_tells
    mov rbx, rdi
    mov r12, rdx
    mov r13d, ecx
    cmp dword ptr [rbx+C_MARKED], 0
    jne 1f
    dec esi
1:  test esi, esi
    jz 2f
    cmp esi, 1
    jne 9f
    # something newer has taken its place
    cmp r13d, [rbx+C_SOURCE]
    jne 9f
    call source_end
9:  done
2:  # somebody wants to have it
    call wl_take_fd
    mov r14d, eax
    cmp r14d, -1
    je 9b
    cmp r13d, [rbx+C_SOURCE]
    jne 8f
    cmp dword ptr [rbx+C_WHO], X_HAS
    jne 8f
    mov r15d, [rbx+T_COUNT]
    cmp r15d, WAITING
    jae 8f
    lea rdi, [rbx+C_LIST]
    lea rsi, [r12+4]
    mov edx, [r12]
    dec edx
    call list_find
    jno 8f
    mov eax, [rax]
    mov [rbx+r15*8+T_QUEUE], r14d
    mov [rbx+r15*8+T_QUEUE+4], eax
    inc dword ptr [rbx+T_COUNT]
    # it must not stop us when it is full
    mov edi, r14d
    mov esi, 4                      # F_SETFL
    mov edx, 0x800
    sys 72
    cmp dword ptr [rbx+T_STATE], 0
    jne 9b
    call send_next
    done
8:  mov edi, r14d
    call sys_close
    done
# rbx: clipboard: takes back what we offer
fn source_end
    mov r12d, [rbx+C_SOURCE]
    mov dword ptr [rbx+C_SOURCE], 0
    test r12d, r12d
    jz 9f
    req r12d, 1
9:  done
leaf copy_answered
    dec dword ptr [rdi+C_UNANSWERED]
    ret

# ---- a program of X has copied something: the desktop is told ----
# rbx: clipboard: asks for the kinds
fn kinds_ask
    xr 24, 0, [wm_window], [rbx+C_ATOM], [atoms+ATARGETS], [rbx+C_KINDS], [rbx+C_TIME]
    done
# rbx: clipboard: they are there
fn kinds_read, 2
    xr 20, 1, [wm_window], [rbx+C_KINDS], 0, 0, MIMES
    mov edi, eax
    call x_reply
    jz 9f
    cmp byte ptr [rax+1], 32
    jne 8f
    mov ecx, [rax+16]
    test ecx, ecx
    jz 8f
    mov eax, MIMES
    cmp ecx, eax
    cmova ecx, eax
    lea rsi, [x_got+32]
    mov edi, offset t_kinds
    xor r12d, r12d
1:  lodsd
    test eax, eax
    jz 2f
    cmp eax, [atoms+ATARGETS]
    je 2f
    cmp eax, [atoms+AMULTIPLE]
    je 2f
    cmp eax, [atoms+ASAVE_TARGETS]
    je 2f
    cmp eax, [atoms+ATIMESTAMP]
    je 2f
    stosd
    inc r12d
2:  dec ecx
    jnz 1b
    test r12d, r12d
    jz 9f
    # their names, all in one go
    mov edi, offset t_list
    call list_empty
    mov r13d, [x_seq]
    xor r14d, r14d
3:  xr 17, 0, [t_kinds+r14*4]
    inc r14d
    cmp r14d, r12d
    jb 3b
    xor r14d, r14d
4:  inc r13d
    mov edi, r13d
    call x_reply
    jz 5f
    movzx edx, word ptr [rax+8]
    lea rsi, [rax+32]
    mov ecx, [t_kinds+r14*4]
    cmp edx, 3000                   # (longer ones do not fit into a message)
    ja 5f
    inv list_add, "offset t_list"
5:  inc r14d
    cmp r14d, r12d
    jb 4b
    # (while we waited, something newer may have come from the desktop)
    cmp dword ptr [rbx+C_FRESH], 0
    jne 9f
    # programs of the desktop know text by another name
    inv list_find, "offset t_list", [mime_text+16], [mime_text+24]
    jno 6f
    mov r12d, [rax]
    inv list_find, "offset t_list", [mime_text], [mime_text+8]
    jyes 6f
    inv list_add, "offset t_list", [mime_text], [mime_text+8], r12
6:  lea rdi, [rbx+C_LIST]
    mov esi, offset t_list
    call list_copy
    mov dword ptr [rbx+C_WHO], X_HAS
    mov dword ptr [rbx+C_TRIES], 0
    inv offer_drop, [rbx+C_OFFER]
    mov dword ptr [rbx+C_OFFER], 0
    call copy_tell
9:  done
8:  # some need a moment
    inc dword ptr [rbx+C_TRIES]
    cmp dword ptr [rbx+C_TRIES], 4
    ja 9b
    call kinds_ask
    done
# rbx: clipboard: offers what X has to the desktop
fn copy_tell
    mov r14d, [rbx+C_SOURCE]
    mov dword ptr [rbx+C_SOURCE], 0
    cmp dword ptr [rbx+C_DEVICE], 0
    je 8f
    # without having been used the desktop does not take it, and does not say so either
    cmp dword ptr [key_serial], 0
    je 8f
    inv wl_new, "offset source_tells", rbx
    mov r15d, eax
    mov ecx, [w_data]
    cmp dword ptr [rbx+C_MARKED], 0
    cmovne ecx, [w_primary]
    req ecx, 0, r15d
    lea r12, [rbx+C_LIST+L_LIST]
    mov r13d, [rbx+C_LIST+L_COUNT]
1:  dec r13d
    js 2f
    req_begin r15d, 0
    mov edi, [r12+4]
    lea rdi, [rbx+rdi+C_LIST]
    mov esi, [r12+8]
    call wl_text
    req_end
    add r12, 16
    jmp 1b
2:  call own_mark
    mov r12, rax
    mov r13, rdx
    req_begin r15d, 0
    inv wl_text, r12, r13
    req_end
    mov [rbx+C_SOURCE], r15d
    cmp dword ptr [rbx+C_MARKED], 0
    jne 3f
    req [rbx+C_DEVICE], 1, r15d, [key_serial]
    jmp 4f
3:  req [rbx+C_DEVICE], 0, r15d, [key_serial]
4:  inc dword ptr [rbx+C_UNANSWERED]
    inv wl_new, "offset copy_answered", rbx
    req 1, 0, eax
8:  # (only now, or for a moment there would be nothing at all)
    test r14d, r14d
    jz 9f
    req r14d, 1
9:  done
# → rax, rdx: a kind that only our own copies have
.section .bss
.balign 8
mark: .skip 48
mark_len: .skip 8
fn own_mark
    cmp qword ptr [mark_len], 0
    jne 1f
    call getpid
    mov ebx, eax
    call sb_begin
    say_ "application/x-app-layer-"
    mov edi, ebx
    call sb_num
    call sb_peek
    mov rsi, rax
    mov edi, offset mark
    mov ecx, edx
    mov [mark_len], rdx
    rep movsb
1:  mov eax, offset mark
    mov rdx, [mark_len]
    done

# ---- and somebody at the desktop wants to have it ----
# rbx: clipboard: goes on with the first one that waits
fn send_next
    mov dword ptr [rbx+T_STATE], 0
    cmp dword ptr [rbx+T_COUNT], 0
    je 9f
    xr 19, 0, [clip_window], [rbx+C_DATA]
    xr 24, 0, [clip_window], [rbx+C_ATOM], [rbx+T_QUEUE+4], [rbx+C_DATA], [rbx+C_TIME]
    mov dword ptr [rbx+T_STATE], 1
    mov dword ptr [rbx+T_INCR], 0
    mov dword ptr [rbx+T_READY], 0
    mov dword ptr [rbx+T_OFFSET], 0
    call send_patience
9:  done
fn send_patience
    call ticks
    add rax, PATIENCE
    mov [rbx+T_UNTIL], rax
    done
# It is through, or will not be
fn send_end
    mov edi, [rbx+T_QUEUE]
    call sys_close
    dec dword ptr [rbx+T_COUNT]
    lea rdi, [rbx+T_QUEUE]
    lea rsi, [rdi+8]
    mov ecx, WAITING-1
    rep movsq
    call send_next
    done
# Takes the next piece from X
fn send_piece
    call send_patience
    xr 20, 1, [clip_window], [rbx+C_DATA], 0, [rbx+T_OFFSET], PIECE/4
    mov edi, eax
    call x_reply
    jz 8f
    mov r12, rax
    mov eax, [r12+8]
    test eax, eax
    jz 8f
    cmp eax, [atoms+AINCR]
    jne 1f
    cmp dword ptr [rbx+T_INCR], 0
    jne 1f
    # it comes in pieces
    mov dword ptr [rbx+T_INCR], 1
    mov dword ptr [rbx+T_STATE], 3
    done
1:  movzx ecx, byte ptr [r12+1]     # bits of an item
    shr ecx, 3
    imul ecx, [r12+16]
    cmp ecx, PIECE
    ja 8f
    test ecx, ecx
    jz 8f
    mov dword ptr [rbx+T_AT], 0
    mov [rbx+T_LEN], ecx
    mov eax, ecx
    shr eax, 2
    add [rbx+T_OFFSET], eax
    mov eax, [r12+12]
    mov [rbx+T_MORE], eax
    lea rsi, [r12+32]
    lea rdi, [rbx+T_PIECE]
    rep movsb
    mov dword ptr [rbx+T_STATE], 2
    call send_write
    done
8:  call send_end
    done
# Gives as much of it as whoever asked takes now
fn send_write
1:  mov edx, [rbx+T_LEN]
    mov eax, [rbx+T_AT]
    sub edx, eax
    jz 2f
    lea rsi, [rbx+rax+T_PIECE]
    mov edi, [rbx+T_QUEUE]
    sys 1
    cmp rax, -11
    je 9f
    cmp rax, -4
    je 1b
    test rax, rax
    jle 8f
    add [rbx+T_AT], eax
    call send_patience
    jmp 1b
2:  cmp dword ptr [rbx+T_MORE], 0
    jne 3f
    cmp dword ptr [rbx+T_INCR], 0
    je 8f
    mov dword ptr [rbx+T_OFFSET], 0
    mov dword ptr [rbx+T_STATE], 3
    cmp dword ptr [rbx+T_READY], 0
    je 9f
    mov dword ptr [rbx+T_READY], 0
3:  call send_piece
9:  done
8:  call send_end
    done

# ---- somebody at the desktop has copied something: X is told ----
fn desk_has
    mov dword ptr [rbx+C_FRESH], 0
    xor r15d, r15d
    cmp dword ptr [rbx+C_OFFER], 0
    je 3f
    # the numbers of all kinds, in one go
    mov r14d, [x_seq]
    mov r13d, [rbx+C_LIST+L_COUNT]
    test r13d, r13d
    jz 3f
    lea r12, [rbx+C_LIST+L_LIST]
1:  mov edi, [r12+4]
    lea rdi, [rbx+rdi+C_LIST]
    mov esi, [r12+8]
    call x_ask_atom
    add r12, 16
    dec r13d
    jnz 1b
    mov r13d, [x_seq]
    sub r13d, r14d
    lea r12, [rbx+C_LIST+L_LIST]
2:  inc r14d
    mov edi, r14d
    call x_reply
    jz 21f
    mov eax, [rax+8]
    mov [r12], eax
21: add r12, 16
    dec r13d
    jnz 2b
    cmp dword ptr [rbx+C_FRESH], 0
    jne 9f                          # (it is something else by now)
    # programs of X know text by another name
    lea rdi, [rbx+C_LIST]
    inv list_find, , [mime_text+16], [mime_text+24]
    jyes 22f
    lea rdi, [rbx+C_LIST]
    inv list_find, , [mime_text], [mime_text+8]
    jno 22f
    mov ecx, [atoms+AUTF8_STRING]
    lea rdi, [rbx+C_LIST]
    mov esi, [rax+4]
    add rsi, rdi
    mov edx, [rax+8]
    call list_add
22: mov r15d, [wm_window]
    mov dword ptr [rbx+C_WHO], DESK_HAS
3:  xr 22, 0, r15d, [rbx+C_ATOM], [rbx+C_TIME]
    # what was ours is not any more
    call source_end
9:  done

# ---- and a program of X wants to have it ----
# rbx: its request
fn x_wants
    mov eax, [rbx+24]
    test eax, eax
    jnz 1f
    mov eax, [rbx+20]               # (that is what old ones mean)
    mov [rbx+24], eax
1:  mov eax, [rbx+16]
    mov r12d, offset clips
    cmp eax, [r12+C_ATOM]
    je 2f
    add r12, C_BYTES
    cmp eax, [r12+C_ATOM]
    jne 8f
2:  cmp dword ptr [r12+C_WHO], DESK_HAS
    jne 8f
    mov eax, [rbx+20]
    cmp eax, [atoms+ATARGETS]
    jne 4f
    # which kinds there are
    mov edi, offset t_kinds
    stosd
    lea rsi, [r12+C_LIST+L_LIST]
    mov ecx, [r12+C_LIST+L_COUNT]
    cmp ecx, MIMES-1
    jbe 3f
    mov ecx, MIMES-1
3:  mov r9d, 1
31: dec ecx
    js 32f
    mov eax, [rsi]
    add rsi, 16
    test eax, eax
    jz 31b
    stosd
    inc r9d
    jmp 31b
32: inv x_set_prop, [rbx+12], [rbx+24], X_ATOM, 32, "offset t_kinds"
    mov edi, [rbx+24]
    call x_told
    done
4:  lea rsi, [r12+C_LIST+L_LIST]
    mov ecx, [r12+C_LIST+L_COUNT]
5:  dec ecx
    js 8f
    cmp [rsi], eax
    je 6f
    add rsi, 16
    jmp 5b
6:  mov r13, rsi
    call get_begin
    jno 8f
    done
8:  xor edi, edi
    call x_told
    done
# rbx: a request, edi: the property the answer is in, or 0: there is none
fn x_told
    mov r12d, edi
    xr_begin 25
    .irp each, [rbx+12], 0, 31, [rbx+4], [rbx+12], [rbx+16], [rbx+20], r12d, 0, 0
    mov edi, \each
    call x_num
    .endr
    xr_end
    done
# rbx: a request, r12: clipboard, r13: the kind there → yes if it was asked for
fn get_begin, 1
    mov r14d, offset gets
    mov ecx, GETS
1:  cmp dword ptr [r14+I_USED], 0
    je 2f
    add r14, I_BYTES
    dec ecx
    jnz 1b
    no
2:  lea rdi, [rbp+v0]
    mov esi, 0x80800                # neither to wait nor to be inherited
    call pipe2
    js 9f
    mov eax, 1
    sub eax, [r12+C_MARKED]
    mov r15d, eax
    req_begin [r12+C_OFFER], r15d
    mov edi, [r13+4]
    lea rdi, [r12+rdi+C_LIST]
    mov esi, [r13+8]
    call wl_text
    req_end
    # (it must not find a pipe that says that it is full)
    mov edi, [rbp+v0+4]
    mov esi, 4
    xor edx, edx
    sys 72
    mov edi, [rbp+v0+4]
    call wl_flush
    mov edi, [rbp+v0+4]
    call sys_close
    mov rdi, r14
    mov ecx, I_PIECE/8
    xor eax, eax
    rep stosq
    mov dword ptr [r14+I_USED], 1
    mov eax, [rbp+v0]
    mov [r14+I_FD], eax
    mov eax, [rbx+4]
    mov [r14+I_TIME], eax
    mov eax, [rbx+12]
    mov [r14+I_WINDOW], eax
    mov eax, [rbx+16]
    mov [r14+I_WHICH], eax
    mov eax, [rbx+20]
    mov [r14+I_KIND], eax
    mov eax, [rbx+24]
    mov [r14+I_PROP], eax
    call get_patience
    yes
9:  no
# r14: something on its way to a program of X
fn get_patience
    call ticks
    add rax, PATIENCE
    mov [r14+I_UNTIL], rax
    done
# Takes what is there
fn get_read
1:  mov edx, PIECE
    mov eax, [r14+I_LEN]
    sub edx, eax
    jz 2f
    lea rsi, [r14+rax+I_PIECE]
    mov edi, [r14+I_FD]
    call sys_read
    cmp rax, -11
    je 9f
    cmp rax, -4
    je 1b
    test rax, rax
    jle 2f
    add [r14+I_LEN], eax
    call get_patience
    jmp 1b
2:  test eax, eax
    jg 3f
    call get_ends
3:  call get_give
9:  done
fn get_ends
    cmp dword ptr [r14+I_END], 0
    jne 9f
    mov dword ptr [r14+I_END], 1
    mov edi, [r14+I_FD]
    call sys_close
9:  done
# Hands on what there is, if it is everything or a whole piece, and if it is wanted
fn get_give, 1
    cmp dword ptr [r14+I_END], 0
    jne 1f
    cmp dword ptr [r14+I_LEN], PIECE
    jb 9f
1:  cmp dword ptr [r14+I_INCR], 0
    jne 3f
    cmp dword ptr [r14+I_END], 0
    je 2f
    # all of it at once
    call get_put
    mov edi, [r14+I_PROP]
    call get_told
    call get_free
    done
2:  # so much that it has to go in pieces: whenever one was taken, the next
    mov dword ptr [r14+I_INCR], 1
    # (what we listen to is the same for windows we manage)
    xr 2, 0, [r14+I_WINDOW], 0x800, 0x400000
    inv window_of, "[r14+I_WINDOW]"
    test rax, rax
    jnz 21f
    mov dword ptr [r14+I_OURS], 1
21: mov eax, [r14+I_LEN]
    mov [rbp+v0], rax
    lea r8, [rbp+v0]
    inv x_set_prop, [r14+I_WINDOW], [r14+I_PROP], [atoms+AINCR], 32, , 1
    mov edi, [r14+I_PROP]
    call get_told
    done
3:  cmp dword ptr [r14+I_ASKED], 0
    je 9f
    mov dword ptr [r14+I_ASKED], 0
    call get_put
    cmp dword ptr [r14+I_LEN], 0    # (that one says that it was the last)
    jne 4f
    call get_free
    done
4:  mov dword ptr [r14+I_LEN], 0
9:  done
fn get_put
    lea r8, [r14+I_PIECE]
    inv x_set_prop, [r14+I_WINDOW], [r14+I_PROP], [r14+I_KIND], 8, , [r14+I_LEN]
    done
# edi: the property, or 0
fn get_told
    mov r12d, edi
    xr_begin 25
    .irp each, [r14+I_WINDOW], 0, 31, [r14+I_TIME], [r14+I_WINDOW], [r14+I_WHICH], [r14+I_KIND], r12d, 0, 0
    mov edi, \each
    call x_num
    .endr
    xr_end
    done
fn get_free
    call get_ends
    cmp dword ptr [r14+I_OURS], 0
    je 1f
    xr 2, 0, [r14+I_WINDOW], 0x800, 0
1:  mov dword ptr [r14+I_USED], 0
    done

# ---- events of X ----
# rbx: event, r12d: its kind → yes if it was for us
fn clip_event
    cmp dword ptr [op_fixes], 0
    je 1f
    cmp r12d, [ev_fixes]
    je owner_new
1:  cmp r12d, 28
    je clip_property
    cmp r12d, 29
    je owner_lost
    cmp r12d, 30
    je 3f
    cmp r12d, 31
    je clip_answer
    no
3:  call x_wants
    yes
# somebody has copied something, or ends
owner_new:
    mov eax, [rbx+12]
    movzx r13d, byte ptr [rbx+1]
    cmp eax, [atoms+A_XSETTINGS_S0]
    jne 1f
    call settings_own
    yes
1:  call clip_of
    jz 9f
    mov r14, rax
    test r13d, r13d
    jnz 2f
    mov eax, [rbx+8]
    cmp eax, [wm_window]
    je 9f
    test eax, eax
    jz 2f
    mov eax, [rbx+16]
    mov [r14+C_TIME], eax
    mov dword ptr [r14+C_TRIES], 0
    mov rbx, r14
    call kinds_ask
    yes
2:  # nobody has it any more: the desktop keeps what it has seen of it
    cmp dword ptr [r14+C_WHO], X_HAS
    jne 9f
    mov dword ptr [r14+C_WHO], 0
    mov rbx, r14
    call source_end
9:  yes
owner_lost:
    mov eax, [rbx+12]
    call clip_of
    jz 9b
    cmp dword ptr [rax+C_WHO], DESK_HAS
    jne 9b
    mov dword ptr [rax+C_WHO], 0
    yes
# a program has answered us
clip_answer:
    mov eax, [rbx+12]
    call clip_of
    jz 9b
    mov r14, rax
    mov eax, [rbx+8]
    mov r15d, [rbx+20]
    cmp eax, [clip_window]
    je 3f
    test r15d, r15d
    jz 9b
    mov eax, [rbx+16]
    cmp eax, [atoms+ATARGETS]
    jne 9b
    mov rbx, r14
    call kinds_read
    yes
3:  mov eax, [rbx+16]
    mov rbx, r14
    cmp dword ptr [rbx+T_STATE], 1
    jne 9b
    cmp eax, [rbx+T_QUEUE+4]
    jne 9b
    test r15d, r15d
    jz 4f
    call send_piece
    yes
4:  call send_end
    yes
clip_property:
    mov eax, [rbx+4]
    cmp eax, [clip_window]
    jne 5f
    # the next piece has arrived
    cmp byte ptr [rbx+16], 0
    jne 9b
    mov eax, [rbx+8]
    mov ebx, offset clips
    cmp eax, [rbx+C_DATA]
    je 4f
    add rbx, C_BYTES
    cmp eax, [rbx+C_DATA]
    jne 9b
4:  cmp dword ptr [rbx+T_INCR], 0
    je 9b
    cmp dword ptr [rbx+T_STATE], 3
    je 41f
    mov dword ptr [rbx+T_READY], 1
    yes
41: call send_piece
    yes
5:  # or one was taken
    cmp byte ptr [rbx+16], 1
    jne 8f
    mov r14d, offset gets
    mov ecx, GETS
6:  cmp dword ptr [r14+I_USED], 0
    je 7f
    cmp dword ptr [r14+I_INCR], 0
    je 7f
    cmp eax, [r14+I_WINDOW]
    jne 7f
    mov edx, [rbx+8]
    cmp edx, [r14+I_PROP]
    jne 7f
    mov dword ptr [r14+I_ASKED], 1
    call get_patience
    call get_give
    yes
7:  add r14, I_BYTES
    dec ecx
    jnz 6b
8:  no
# eax: a selection of X → rax: which clipboard that is, or 0
leaf clip_of
    mov ecx, eax
    mov eax, offset clips
    cmp ecx, [rax+C_ATOM]
    je 1f
    add rax, C_BYTES
    cmp ecx, [rax+C_ATOM]
    je 1f
    xor eax, eax
1:  test rax, rax
    ret

# ---- waiting ----
# rdi: where to put what is waited for → rax: behind it, rdx: how long to wait at most, or -1
fn clips_poll, 1
    mov r12, rdi
    call clip_devices
    mov ebx, offset clips
    mov r15d, 2
1:  cmp dword ptr [rbx+C_FRESH], 0
    je 2f
    call desk_has
    cmp qword ptr [quit], 0
    je 1b
2:  add rbx, C_BYTES
    dec r15d
    jnz 1b
    call flush_all
    mov qword ptr [rbp+v0], -1      # until when
    mov r13d, offset polled
    mov ebx, offset clips
    mov r15d, 2
3:  cmp dword ptr [rbx+T_STATE], 0
    je 5f
    mov rax, [rbx+T_UNTIL]
    cmp rax, [rbp+v0]
    jae 4f
    mov [rbp+v0], rax
4:  cmp dword ptr [rbx+T_STATE], 2
    jne 5f
    mov eax, [rbx+T_QUEUE]
    mov [r12], eax
    mov dword ptr [r12+4], 4        # when it takes more
    add r12, 8
    mov [r13], rbx
    add r13, 8
5:  add rbx, C_BYTES
    dec r15d
    jnz 3b
    mov ebx, offset gets
    mov r15d, GETS
6:  cmp dword ptr [rbx+I_USED], 0
    je 8f
    mov rax, [rbx+I_UNTIL]
    cmp rax, [rbp+v0]
    jae 7f
    mov [rbp+v0], rax
7:  cmp dword ptr [rbx+I_END], 0
    jne 8f
    cmp dword ptr [rbx+I_LEN], PIECE
    jae 8f
    mov eax, [rbx+I_FD]
    mov [r12], eax
    mov dword ptr [r12+4], 1        # when there is more
    add r12, 8
    mov [r13], rbx
    add r13, 8
8:  add rbx, I_BYTES
    dec r15d
    jnz 6b
    # events may have come while we asked
    xor edx, edx
    call x_queued
    mov edx, 0
    jnz 9f
    mov rdx, -1
    cmp [rbp+v0], rdx
    je 9f
    call ticks
    mov rdx, [rbp+v0]
    sub rdx, rax
    mov eax, 0
    cmovl rdx, rax
9:  mov rax, r12
    done
# rdi, rsi: that, with what is ready
fn clips_ready
    mov r12, rdi
    mov r13, rsi
    mov r15d, offset polled
1:  cmp r12, r13
    jae 4f
    mov rbx, [r15]
    cmp word ptr [r12+6], 0
    je 3f
    cmp rbx, offset gets
    jae 2f
    cmp dword ptr [rbx+T_STATE], 2
    jne 3f
    call send_write
    jmp 3f
2:  mov r14, rbx
    call get_read
3:  add r12, 8
    add r15, 8
    jmp 1b
4:  # who has done nothing for too long
    call ticks
    mov r12, rax
    mov ebx, offset clips
    mov r15d, 2
5:  cmp dword ptr [rbx+T_STATE], 0
    je 6f
    cmp r12, [rbx+T_UNTIL]
    jb 6f
    call send_end
6:  add rbx, C_BYTES
    dec r15d
    jnz 5b
    mov r14d, offset gets
    mov r15d, GETS
7:  cmp dword ptr [r14+I_USED], 0
    je 8f
    cmp r12, [r14+I_UNTIL]
    jb 8f
    cmp dword ptr [r14+I_INCR], 0
    jne 71f
    xor edi, edi
    call get_told
71: call get_free
8:  add r14, I_BYTES
    dec r15d
    jnz 7b
    done
