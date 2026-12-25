# For the files that talk to the display server. A message to it is an object, a number for what is asked, and up to six numbers:
#
#     req [surface], 6              # commit
#
# One with text in it is put together by hand: req_begin, wl_num and wl_text, req_end. wl_num keeps every register but edi.
.macro req_begin object, what
    mov edi, \object
    mov dword ptr [wl_what], \what
    call wl_begin
.endm
.macro req_end
    call wl_end
.endm
.macro req object, what, a, b, c, d, e, f
    req_begin "\object", \what
    .irp each, "\a", "\b", "\c", "\d", "\e", "\f"
    .ifnb \each
    mov edi, \each
    call wl_num
    .endif
    .endr
    call wl_end
.endm

# What objects of the display server call when they have something to say: rdi: what was given with the object, esi: what it is, rdx: its
# arguments, ecx: the object.

# ---- a picture the window is drawn into ----
.set B_MAP, 0                       # its memory
.set B_ROOM, 8                      # bytes of that
.set B_FD, 16
.set B_POOL, 24
.set B_ID, 32                       # 0: none of this size yet
.set B_W, 40
.set B_H, 44
.set B_BUSY, 48                     # the display server is reading it
.set B_STALE, 64                    # what has changed since it was drawn: left, top, right, bottom
.set B_BYTES, 80
.set BUFFERS, 4

# ---- what is wanted of the display server ----
# wanted NAME, VERSION, WHERE, WHO, HOWMUCH: the interface, the newest version of it we know, where its object goes, who listens to it, and
# where its version goes
.macro wanted name, most, at, listener, version=0
    .pushsection .rodata.text, "a", @progbits
771: .ascii "\name"
772: .byte 0
    .popsection
    .quad 771b, 772b-771b, \most, \at, \listener, \version
.endm
