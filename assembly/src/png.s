# Reads PNG pictures.
.include "macros.inc"

.section .bss
.balign 16
z_lengths: .skip 336
z_order_lengths: .skip 32
z_lit: .skip 65536                  # what the next 15 bits stand for: a symbol, and in the lower four how many of them it takes
z_dist: .skip 65536
z_codes: .skip 1024
z_lit_bits: .skip 4
z_dist_bits: .skip 4
z_next: .skip 64
z_count: .skip 64

.section .rodata
.balign 4
z_len_base: .long 3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258,0,0,0
z_dist_base: .long 1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577,0,0
z_len_more: .byte 0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0,0,0,0
z_dist_more: .byte 0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13,0,0
z_order: .byte 16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15

# Makes the table for a set of codes. rdi: how long each is (a byte), esi: how many, rdx: the table → eax: the longest, or -1 if they
# cannot be right
fn z_table
    mov r12, rdi
    mov r13d, esi
    mov r14, rdx
    mov edi, offset z_count
    xor eax, eax
    mov ecx, 8
    rep stosq
    xor ecx, ecx
    xor ebx, ebx                    # the longest
1:  movzx eax, byte ptr [r12+rcx]
    inc dword ptr [z_count+rax*4]
    cmp ebx, eax
    cmovb ebx, eax
    inc ecx
    cmp ecx, r13d
    jb 1b
    mov dword ptr [z_count], 0
    test ebx, ebx
    jz 8f
    # the first code of each length
    xor eax, eax
    mov ecx, 1
2:  mov edx, [z_count+rcx*4-4]
    add eax, edx
    add eax, eax
    mov [z_next+rcx*4], eax
    mov edx, eax
    add edx, [z_count+rcx*4]
    mov esi, 1
    shl esi, cl
    cmp edx, esi
    ja 9f                           # more codes than there can be
    inc ecx
    cmp ecx, 15
    jbe 2b
    # nothing yet
    mov rdi, r14
    mov eax, 0xffff
    mov ecx, ebx
    mov edx, 1
    shl edx, cl
    mov ecx, edx
    rep stosw
    xor r15d, r15d
3:  movzx ecx, byte ptr [r12+r15]
    test ecx, ecx
    jz 6f
    mov eax, [z_next+rcx*4]
    inc dword ptr [z_next+rcx*4]
    # its bits come the other way round
    xor edx, edx
    mov esi, ecx
4:  shr eax, 1
    adc edx, edx
    dec esi
    jnz 4b
    mov eax, r15d
    shl eax, 4
    or eax, ecx
    mov esi, 1
    shl esi, cl
    mov edi, 1
    mov ecx, ebx
    shl edi, cl
5:  mov [r14+rdx*2], ax
    add edx, esi
    cmp edx, edi
    jb 5b
6:  inc r15d
    cmp r15d, r13d
    jb 3b
8:  mov eax, ebx
    done
9:  mov eax, -1
    done

# Unpacks. rdi, rsi: packed (zlib), rdx, rcx: where to, and how much there should be → rax: how much there was, or -1
.macro z_need                       # at least 33 bits, or all there are
    cmp r9d, 32
    ja 779f
778: cmp r12, r13
    jae 779f
    movzx eax, byte ptr [r12]
    inc r12
    mov ecx, r9d
    shl rax, cl
    or rbx, rax
    add r9d, 8
    cmp r9d, 56
    jbe 778b
779:
.endm
fn inflate, 6
    mov [rbp+v0], rdx
    lea r15, [rdx+rcx]              # the end of the room
    mov r14, rdx                    # where the next byte goes
    lea r12, [rdi+2]
    lea r13, [rdi+rsi]
    xor ebx, ebx                    # bits, the next one lowest
    xor r9d, r9d                    # how many
1:  # ---- a block ----
    z_need
    cmp r9d, 3
    jb 90f
    mov eax, ebx
    and eax, 1
    mov [rbp+v1], rax               # the last one
    mov edx, ebx
    shr edx, 1
    and edx, 3
    shr rbx, 3
    sub r9d, 3
    cmp edx, 1
    je 20f
    cmp edx, 2
    je 30f
    ja 90f
    # as it is
    mov ecx, r9d
    and ecx, 7
    shr rbx, cl
    sub r9d, ecx
    mov eax, r9d
    shr eax, 3
    sub r12, rax                    # (what was taken too much)
    xor ebx, ebx
    xor r9d, r9d
    lea rax, [r12+4]
    cmp rax, r13
    ja 90f
    movzx ecx, word ptr [r12]
    mov r12, rax
    mov rax, r13
    sub rax, r12
    cmp rcx, rax
    ja 90f
    mov rax, r15
    sub rax, r14
    cmp rcx, rax
    ja 90f
    mov rsi, r12
    mov rdi, r14
    add r12, rcx
    add r14, rcx
    rep movsb
    jmp 80f
20: # the codes everybody knows
    mov edi, offset z_lengths
    mov al, 8
    mov ecx, 144
    rep stosb
    mov al, 9
    mov ecx, 112
    rep stosb
    mov al, 7
    mov ecx, 24
    rep stosb
    mov al, 8
    mov ecx, 8
    rep stosb
    push r9
    push r9
    inv z_table, "offset z_lengths", 288, "offset z_lit"
    mov [z_lit_bits], eax
    mov edi, offset z_lengths
    mov al, 5
    mov ecx, 32
    rep stosb
    inv z_table, "offset z_lengths", 32, "offset z_dist"
    mov [z_dist_bits], eax
    pop r9
    pop r9
    jmp 40f
30: # its own codes
    z_need
    cmp r9d, 14
    jb 90f
    mov eax, ebx
    and eax, 31
    add eax, 257
    mov [rbp+v2], rax               # letters and lengths
    mov eax, ebx
    shr eax, 5
    and eax, 31
    inc eax
    mov [rbp+v3], rax               # distances
    mov eax, ebx
    shr eax, 10
    and eax, 15
    add eax, 4
    mov r8d, eax
    shr rbx, 14
    sub r9d, 14
    cmp qword ptr [rbp+v2], 286
    ja 90f
    mov qword ptr [z_order_lengths], 0
    mov qword ptr [z_order_lengths+8], 0
    mov qword ptr [z_order_lengths+16], 0
    xor r10d, r10d
31: z_need
    cmp r9d, 3
    jb 90f
    movzx ecx, byte ptr [z_order+r10]
    mov eax, ebx
    and eax, 7
    mov [z_order_lengths+rcx], al
    shr rbx, 3
    sub r9d, 3
    inc r10d
    cmp r10d, r8d
    jb 31b
    push r9
    push r9
    inv z_table, "offset z_order_lengths", 19, "offset z_codes"
    pop r9
    pop r9
    cmp eax, 0
    jle 90f
    mov [rbp+v4], rax
    xor r10d, r10d
    mov r8, [rbp+v2]
    add r8, [rbp+v3]
32: z_need
    mov ecx, [rbp+v4]
    mov eax, 1
    shl eax, cl
    dec eax
    and eax, ebx
    movzx eax, word ptr [z_codes+rax*2]
    cmp eax, 0xffff
    je 90f
    mov ecx, eax
    and ecx, 15
    shr rbx, cl
    sub r9d, ecx
    js 90f
    shr eax, 4
    cmp eax, 16
    jae 33f
    mov [z_lengths+r10], al
    inc r10d
    jmp 38f
33: je 34f
    cmp eax, 17
    je 35f
    mov eax, ebx                    # 11 to 138 times none
    and eax, 127
    add eax, 11
    mov ecx, 7
    xor edx, edx
    jmp 36f
34: test r10d, r10d                 # the last one again
    jz 90f
    movzx edx, byte ptr [z_lengths+r10-1]
    mov eax, ebx
    and eax, 3
    add eax, 3
    mov ecx, 2
    jmp 36f
35: mov eax, ebx
    and eax, 7
    add eax, 3
    mov ecx, 3
    xor edx, edx
36: shr rbx, cl
    sub r9d, ecx
    js 90f
    lea ecx, [r10+rax]
    cmp ecx, r8d
    ja 90f
37: mov [z_lengths+r10], dl
    inc r10d
    dec eax
    jnz 37b
38: cmp r10d, r8d
    jb 32b
    push r9
    push r9
    inv z_table, "offset z_lengths", [rbp+v2], "offset z_lit"
    mov [z_lit_bits], eax
    mov rax, [rbp+v2]
    lea rdi, [z_lengths+rax]
    inv z_table, , [rbp+v3], "offset z_dist"
    mov [z_dist_bits], eax
    pop r9
    pop r9
    cmp dword ptr [z_dist_bits], 0
    jl 90f
40: mov ecx, [z_lit_bits]
    cmp ecx, 0
    jle 90f
    mov eax, 1
    shl eax, cl
    lea r10d, [rax-1]
    mov ecx, [z_dist_bits]
    mov eax, 1
    shl eax, cl
    lea r11d, [rax-1]
41: # ---- its content ----
    z_need
42: mov eax, ebx
    and eax, r10d
    movzx eax, word ptr [z_lit+rax*2]
    cmp eax, 0xffff
    je 90f
    mov ecx, eax
    and ecx, 15
    shr rbx, cl
    sub r9d, ecx
    js 90f
    shr eax, 4
    cmp eax, 256
    jae 43f
    cmp r14, r15
    jae 90f
    mov [r14], al
    inc r14
    cmp r9d, 20                     # (a length can take as much)
    jae 42b
    jmp 41b
43: je 80f
    sub eax, 257
    cmp eax, 28
    ja 90f
    mov r8d, [z_len_base+rax*4]
    movzx ecx, byte ptr [z_len_more+rax]
    mov eax, 1
    shl eax, cl
    dec eax
    and eax, ebx
    add r8d, eax
    shr rbx, cl
    sub r9d, ecx
    js 90f
    z_need
    mov eax, ebx
    and eax, r11d
    movzx eax, word ptr [z_dist+rax*2]
    cmp eax, 0xffff
    je 90f
    mov ecx, eax
    and ecx, 15
    jz 90f
    shr rbx, cl
    sub r9d, ecx
    js 90f
    shr eax, 4
    cmp eax, 29
    ja 90f
    mov edx, [z_dist_base+rax*4]
    movzx ecx, byte ptr [z_dist_more+rax]
    mov eax, 1
    shl eax, cl
    dec eax
    and eax, ebx
    add edx, eax
    shr rbx, cl
    sub r9d, ecx
    js 90f
    mov rsi, r14
    sub rsi, rdx
    cmp rsi, [rbp+v0]
    jb 90f
    mov rax, r15
    sub rax, r14
    cmp r8, rax
    ja 90f
    mov rdi, r14
    mov ecx, r8d
    add r14, r8
    rep movsb
    jmp 41b
80: cmp qword ptr [rbp+v1], 0
    je 1b
    mov rax, r14
    sub rax, [rbp+v0]
    done
90: mov rax, -1
    done

# ---- the picture ----
.section .bss
.balign 8
png_palette: .skip 1024             # as pixels
png_trns: .skip 16                  # the colour that stands for nothing, 16 bits each
png_has_trns: .skip 8

# rdi, rsi: what is in the file → rax: width, height (32 bits each), pixels (blue, green, red, opacity; multiplied by it); or 0
fn png_read, 16
    .set p_w, v0
    .set p_h, v1
    .set p_depth, v2
    .set p_type, v3
    .set p_lace, v4
    .set p_packed, v5
    .set p_plen, v6
    .set p_mark, v7
    .set p_raw, v8
    .set p_each, v9                 # bits of a pixel
    .set p_out, v10
    .set p_pass, v11
    .set p_pw, v12
    .set p_ph, v13
    .set p_row, v14
    .set p_at, v15
    mov r12, rdi
    lea r13, [rdi+rsi]
    cmp rsi, 57
    jb 90f
    mov rax, 0x0a1a0a0d474e5089
    cmp [r12], rax
    jne 90f
    mov eax, [r12+16]
    bswap eax
    mov [rbp+p_w], rax
    mov ecx, [r12+20]
    bswap ecx
    mov [rbp+p_h], rcx
    test eax, eax
    jz 90f
    test ecx, ecx
    jz 90f
    cmp eax, 16384
    ja 90f
    cmp ecx, 16384
    ja 90f
    imul rax, rcx
    cmp rax, 64*1024*1024
    ja 90f
    movzx eax, byte ptr [r12+24]
    mov [rbp+p_depth], rax
    movzx ecx, byte ptr [r12+25]
    mov [rbp+p_type], rcx
    movzx edx, byte ptr [r12+28]
    mov [rbp+p_lace], rdx
    cmp ecx, 6
    ja 90f
    mov edx, 1
    cmp ecx, 0
    je 1f
    cmp ecx, 3
    je 1f
    cmp ecx, 4
    je 11f
    cmp ecx, 6
    je 12f
    cmp ecx, 2
    jne 90f
    mov edx, 3
    jmp 1f
11: mov edx, 2
    jmp 1f
12: mov edx, 4
1:  imul edx, eax
    mov [rbp+p_each], rdx
    cmp eax, 16
    ja 90f
    lea ecx, [rax-1]
    test eax, ecx                   # 1, 2, 4, 8 or 16
    jnz 90f
    # its pieces
    mov rdi, [rbp+p_w]
    imul rdi, [rbp+p_h]
    lea rdi, [rdi*4+16]
    call alloc
    mov [rbp+p_out], rax
    call heap_mark
    mov [rbp+p_mark], rax
    mov rdi, r13
    sub rdi, r12
    call alloc
    mov [rbp+p_packed], rax
    mov qword ptr [rbp+p_plen], 0
    mov qword ptr [png_has_trns], 0
    lea rbx, [r12+8]
2:  lea rax, [rbx+12]
    cmp rax, r13
    ja 30f
    mov r14d, [rbx]
    bswap r14d                      # how long it is
    lea rax, [rbx+r14+12]
    cmp rax, r13
    ja 30f
    lea rsi, [rbx+8]
    mov edx, [rbx+4]
    lea rbx, [rbx+r14+12]
    cmp edx, 0x54414449             # IDAT
    je 21f
    cmp edx, 0x45544c50             # PLTE
    je 22f
    cmp edx, 0x534e5274             # tRNS
    je 25f
    cmp edx, 0x444e4549             # IEND
    jne 2b
    jmp 30f
21: mov rdi, [rbp+p_packed]
    add rdi, [rbp+p_plen]
    add [rbp+p_plen], r14
    mov rcx, r14
    rep movsb
    jmp 2b
22: mov edi, offset png_palette
    mov ecx, 256
    mov eax, 0xff000000
    rep stosd
    xor ecx, ecx
23: lea eax, [rcx+rcx*2+3]
    cmp eax, r14d
    ja 2b
    cmp ecx, 256
    jae 2b
    lea eax, [rcx+rcx*2]
    movzx edx, byte ptr [rsi+rax]
    shl edx, 8
    mov dl, [rsi+rax+1]
    shl edx, 8
    mov dl, [rsi+rax+2]
    or edx, 0xff000000
    mov [png_palette+rcx*4], edx
    inc ecx
    jmp 23b
25: mov qword ptr [png_has_trns], 1
    cmp qword ptr [rbp+p_type], 3
    je 27f
    xor ecx, ecx
26: cmp ecx, 3
    jae 2b
    lea eax, [rcx+rcx+2]
    cmp eax, r14d
    ja 2b
    mov ax, [rsi+rcx*2]
    xchg al, ah
    mov [png_trns+rcx*2], ax
    inc ecx
    jmp 26b
27: xor ecx, ecx
28: cmp ecx, r14d
    jae 2b
    cmp ecx, 256
    jae 2b
    mov al, [rsi+rcx]
    mov [png_palette+rcx*4+3], al
    inc ecx
    jmp 28b

30: # ---- unpacked ----
    # (room for each line and the byte before it, for each of the seven pictures of an interlaced one)
    mov rax, [rbp+p_w]
    add rax, 7
    imul rax, [rbp+p_each]
    shr rax, 3
    add rax, 8
    mov rcx, [rbp+p_h]
    add rcx, 8
    imul rax, rcx
    cmp qword ptr [rbp+p_lace], 0
    je 31f
    add rax, rax
31: mov r14, rax
    mov rdi, rax
    call alloc
    mov [rbp+p_raw], rax
    inv inflate, [rbp+p_packed], [rbp+p_plen], [rbp+p_raw], r14
    cmp rax, -1
    je 80f
    mov r14, [rbp+p_raw]            # the line that is read
    lea r15, [r14+rax]              # the end
    mov qword ptr [rbp+p_pass], 7   # (all of it: from 0, 0 in steps of 1)
    cmp qword ptr [rbp+p_lace], 0
    je 4f
    mov qword ptr [rbp+p_pass], 0
4:  # ---- one picture ----
    mov rbx, [rbp+p_pass]
    shl ebx, 2
    movzx eax, byte ptr [passes+rbx]
    movzx ecx, byte ptr [passes+rbx+2]
    mov rdx, [rbp+p_w]
    sub rdx, rax
    jle 7f
    lea rax, [rdx+rcx-1]
    xor edx, edx
    div rcx
    mov [rbp+p_pw], rax
    movzx eax, byte ptr [passes+rbx+1]
    movzx ecx, byte ptr [passes+rbx+3]
    mov rdx, [rbp+p_h]
    sub rdx, rax
    jle 7f
    lea rax, [rdx+rcx-1]
    xor edx, edx
    div rcx
    mov [rbp+p_ph], rax
    mov rax, [rbp+p_pw]
    imul rax, [rbp+p_each]
    add rax, 7
    shr rax, 3
    mov [rbp+p_row], rax            # bytes of a line
    mov qword ptr [rbp+p_at], 0
5:  mov rax, [rbp+p_at]
    cmp rax, [rbp+p_ph]
    jae 7f
    lea rax, [r14+1]
    add rax, [rbp+p_row]
    cmp rax, r15
    ja 80f
    # what stands there is the difference to its neighbours
    movzx edx, byte ptr [r14]
    lea rdi, [r14+1]
    mov rsi, rdi
    sub rsi, [rbp+p_row]
    dec rsi                         # the line above
    cmp qword ptr [rbp+p_at], 0
    jne 51f
    mov esi, offset png_nothing     # (nothing is above the first)
51: mov rcx, [rbp+p_row]
    mov r8, [rbp+p_each]
    add r8, 7
    shr r8, 3                       # bytes to the pixel on the left
    call unfilter
    # and into the picture
    mov rax, [rbp+p_at]
    movzx ecx, byte ptr [passes+rbx+3]
    imul rax, rcx
    movzx ecx, byte ptr [passes+rbx+1]
    add rax, rcx
    imul rax, [rbp+p_w]
    movzx ecx, byte ptr [passes+rbx]
    add rax, rcx
    mov rdi, [rbp+p_out]
    lea rdi, [rdi+rax*4+8]
    movzx esi, byte ptr [passes+rbx+2]
    lea rdx, [r14+1]
    mov rcx, [rbp+p_pw]
    mov r8, [rbp+p_type]
    mov r9, [rbp+p_depth]
    call png_line
    add r14, [rbp+p_row]
    inc r14
    inc qword ptr [rbp+p_at]
    jmp 5b
7:  inc qword ptr [rbp+p_pass]
    cmp qword ptr [rbp+p_pass], 7
    jb 4b
    mov rdi, [rbp+p_mark]
    call heap_release
    mov rax, [rbp+p_out]
    mov ecx, [rbp+p_w]
    mov [rax], ecx
    mov ecx, [rbp+p_h]
    mov [rax+4], ecx
    test rax, rax
    done
80: mov rdi, [rbp+p_out]
    call heap_release
90: no
.section .rodata
passes: .byte 0,0,8,8, 4,0,8,8, 0,4,4,8, 2,0,4,4, 0,2,2,4, 1,0,2,2, 0,1,1,2, 0,0,1,1    # from x, y, in steps of
.section .bss
.balign 8
png_nothing: .skip 16384*8+16

# Undoes the filter of a line. edx: which, rdi: the line, rsi: the one above, rcx: bytes, r8: bytes to the pixel on the left
leaf unfilter
    test rcx, rcx
    jz 9f
    xor r9d, r9d
    cmp edx, 1
    je 1f
    cmp edx, 2
    je 2f
    cmp edx, 3
    je 3f
    cmp edx, 4
    je 4f
9:  ret
1:  mov r9, r8
11: cmp r9, rcx
    jae 9b
    mov r10, r9
    sub r10, r8
    mov al, [rdi+r10]
    add [rdi+r9], al
    inc r9
    jmp 11b
2:  lea r10, [r9+16]
    cmp r10, rcx
    ja 21f
    movdqu xmm0, [rdi+r9]
    movdqu xmm1, [rsi+r9]
    paddb xmm0, xmm1
    movdqu [rdi+r9], xmm0
    mov r9, r10
    jmp 2b
21: cmp r9, rcx
    jae 9b
    mov al, [rsi+r9]
    add [rdi+r9], al
    inc r9
    jmp 21b
3:  xor eax, eax
    cmp r9, r8
    jb 31f
    mov r10, r9
    sub r10, r8
    movzx eax, byte ptr [rdi+r10]
31: movzx edx, byte ptr [rsi+r9]
    add eax, edx
    shr eax, 1
    add [rdi+r9], al
    inc r9
    cmp r9, rcx
    jb 3b
    ret
4:  # the one of left, above and above left that is closest to left + above - above left
    push rbx
    push r12
    push r13
41: xor eax, eax                    # left
    xor r11d, r11d                  # above left
    cmp r9, r8
    jb 42f
    mov r10, r9
    sub r10, r8
    movzx eax, byte ptr [rdi+r10]
    movzx r11d, byte ptr [rsi+r10]
42: movzx edx, byte ptr [rsi+r9]    # above
    mov ebx, edx
    sub ebx, r11d                   # how far left is away
    mov r12d, eax
    sub r12d, r11d                  # above
    lea r13d, [rbx+r12]             # above left
    mov r10d, ebx
    neg r10d
    cmovns ebx, r10d
    mov r10d, r12d
    neg r10d
    cmovns r12d, r10d
    mov r10d, r13d
    neg r10d
    cmovns r13d, r10d
    cmp ebx, r12d
    ja 43f
    cmp ebx, r13d
    jbe 45f
43: cmp r12d, r13d
    ja 44f
    mov eax, edx
    jmp 45f
44: mov eax, r11d
45: add [rdi+r9], al
    inc r9
    cmp r9, rcx
    jb 41b
    pop r13
    pop r12
    pop rbx
    ret

# Pixels of a line. rdi: where to, esi: steps between them, rdx: the line, ecx: how many, r8d: type, r9d: bits of a part
fn png_line, 2
    mov r12, rdx
    mov r13d, ecx
    lea r14, [rsi*4]
    mov r15d, r9d
    mov [rbp+v0], r8
    xor ebx, ebx                    # the bit it is at, for small ones
    cmp r15d, 8
    jb 60f
    je 1f
1:  mov r8, [rbp+v0]
    mov r10d, r15d
    shr r10d, 3                     # bytes of a part
2:  movzx eax, byte ptr [r12]
    cmp r8d, 3
    je 30f
    cmp r8d, 2
    je 20f
    cmp r8d, 6
    je 20f
    # grey
    mov ecx, 255
    cmp r8d, 4
    je 11f
    cmp qword ptr [png_has_trns], 0
    je 12f
    movzx edx, byte ptr [r12]
    cmp r10d, 1
    je 10f
    shl edx, 8
    mov dl, [r12+1]
10: cmp dx, [png_trns]
    jne 12f
    xor ecx, ecx
    jmp 12f
11: add r12, r10
    movzx ecx, byte ptr [r12]
12: add r12, r10
    mov edx, eax
    mov r11d, eax
    jmp 50f
20: movzx edx, byte ptr [r12+r10]
    movzx r11d, byte ptr [r12+r10*2]
    lea r9, [r10+r10*2]
    mov ecx, 255
    cmp r8d, 6
    je 22f
    cmp qword ptr [png_has_trns], 0
    je 23f
    # is it the colour that stands for nothing?
    push rax
    push rdx
    cmp r10d, 1
    jne 21f
    cmp ax, [png_trns]
    jne 24f
    cmp dx, [png_trns+2]
    jne 24f
    cmp r11w, [png_trns+4]
    jne 24f
    xor ecx, ecx
    jmp 24f
21: shl eax, 8
    mov al, [r12+1]
    cmp ax, [png_trns]
    jne 24f
    shl edx, 8
    mov dl, [r12+3]
    cmp dx, [png_trns+2]
    jne 24f
    mov eax, r11d
    shl eax, 8
    mov al, [r12+5]
    cmp ax, [png_trns+4]
    jne 24f
    xor ecx, ecx
24: pop rdx
    pop rax
    jmp 23f
22: movzx ecx, byte ptr [r12+r9]
    add r9, r10
23: add r12, r9
50: # eax red, edx green, r11d blue, ecx opacity
    cmp ecx, 255
    je 52f
    push rdi
    call by_opacity
    mov edi, eax
    mov eax, edx
    call by_opacity
    mov edx, eax
    mov eax, r11d
    call by_opacity
    mov r11d, eax
    mov eax, edi
    pop rdi
52: shl ecx, 8
    or ecx, eax
    shl ecx, 8
    or ecx, edx
    shl ecx, 8
    or ecx, r11d
    mov [rdi], ecx
    add rdi, r14
    dec r13d
    jnz 2b
    done
30: inc r12
31: mov eax, [png_palette+rax*4]
    movzx r11d, al
    movzx edx, ah
    mov ecx, eax
    shr ecx, 24
    shr eax, 16
    and eax, 255
    jmp 50b
60: # several in a byte
    movzx eax, byte ptr [r12]
    mov ecx, 8
    sub ecx, ebx
    sub ecx, r15d
    shr eax, cl
    mov ecx, r15d
    mov edx, 1
    shl edx, cl
    dec edx
    and eax, edx
    mov r9d, edx
    add ebx, r15d
    cmp ebx, 8
    jb 61f
    xor ebx, ebx
    inc r12
61: cmp qword ptr [rbp+v0], 3
    jne 62f
    mov eax, [png_palette+rax*4]
    jmp 64f
62: mov r10d, eax
    imul eax, eax, 255
    xor edx, edx
    div r9d
    imul eax, eax, 0x010101
    or eax, 0xff000000
    cmp qword ptr [png_has_trns], 0
    je 64f
    cmp r10w, [png_trns]
    jne 64f
    xor eax, eax
64: mov ecx, eax
    shr ecx, 24
    cmp ecx, 255
    je 65f
    movzx r11d, al
    movzx edx, ah
    shr eax, 16
    and eax, 255
    push rdi
    call by_opacity
    mov edi, eax
    mov eax, edx
    call by_opacity
    mov edx, eax
    mov eax, r11d
    call by_opacity
    shl ecx, 8
    or ecx, edi
    shl ecx, 8
    or ecx, edx
    shl ecx, 8
    or eax, ecx
    pop rdi
65: mov [rdi], eax
    add rdi, r14
    dec r13d
    jnz 60b
    done
# eax: a part of a colour, ecx: its opacity → eax. Changes nothing else.
leaf by_opacity
    imul eax, ecx
    add eax, 128
    push rcx
    mov ecx, eax
    shr ecx, 8
    add eax, ecx
    shr eax, 8
    pop rcx
    ret
