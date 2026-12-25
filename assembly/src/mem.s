# Memory. Everything is taken from one long stretch and never given back piece by piece: what a job needs goes away with the job.
.include "macros.inc"

.section .bss
.balign 8
.globl heap_at, heap_end
heap_at: .skip 8
heap_end: .skip 8
.globl error
error: .skip 16                     # why the last thing that failed did

.set HEAP_BYTES, 0x100000000

leaf heap_init
    sub rsp, 8
    mov rdi, HEAP_BYTES
    call map_private
    add rsp, 8
    mov [heap_at], rax
    mov rcx, HEAP_BYTES
    add rcx, rax
    mov [heap_end], rcx
    jmp sb_init

# rdi: bytes → rax: that much, all zero. rcx and rdx are changed, nothing else is.
leaf alloc
    mov rax, [heap_at]
    lea rcx, [rax+rdi+7]
    and rcx, -8
    cmp rcx, [heap_end]
    ja 1f
    mov [heap_at], rcx
    ret
1:  lit rdi, rsi, "out of memory\n"
    jmp die

# What is taken from here on can be given back all at once. → rax: a mark
leaf heap_mark
    mov rax, [heap_at]
    ret
# rdi: a mark: gives back what was taken since
leaf heap_release
    mov rcx, [heap_at]
    mov [heap_at], rdi
    sub rcx, rdi
    shr rcx, 3
    xor eax, eax
    rep stosq
    ret

# rdi, rsi: string, rdx: table (see `strs`) → yes if it is in there
fn in_table
    mov r12, rdi
    mov r13, rsi
    mov rbx, rdx
1:  cmp qword ptr [rbx], 0
    je 2f
    inv str_eq, r12, r13, [rbx], [rbx+8]
    jyes 3f
    add rbx, 16
    jmp 1b
2:  no
3:  yes

# rdi, rsi: says this and ends
leaf die
    mov rdx, rsi
    mov rsi, rdi
    mov edi, 2
    sys 1
    mov edi, 1
    jmp exit

# rdi, rsi: a string → rax, rdx: a copy with a zero after it
fn dup
    mov r12, rdi
    mov r13, rsi
    lea rdi, [rsi+1]
    call alloc
    mov rdi, rax
    mov rsi, r12
    mov rcx, r13
    rep movsb
    mov byte ptr [rdi], 0
    mov rdx, r13
    test rax, rax
    done

# rdi: list, rsi: bytes of one item
leaf vec_init
    mov qword ptr [rdi+VEC_AT], 0
    mov qword ptr [rdi+VEC_LEN], 0
    mov qword ptr [rdi+VEC_CAP], 0
    mov [rdi+VEC_EACH], rsi
    ret
# rdi: bytes of one item → rax: a new list
leaf vec_new
    push rdi
    mov edi, VEC_SIZE
    call alloc
    pop rsi
    mov [rax+VEC_EACH], rsi
    ret

# rdi: list → rax: a new last item, all zero. Items move when the list grows, so none may be pointed at meanwhile.
fn vec_push
    mov rbx, rdi
    mov rax, [rbx+VEC_LEN]
    cmp rax, [rbx+VEC_CAP]
    jb 1f
    lea r12, [rax+rax]
    cmp r12, 8
    mov ecx, 8
    cmovb r12, rcx
    mov rdi, r12
    imul rdi, [rbx+VEC_EACH]
    call alloc
    mov r13, rax
    mov rdi, rax
    mov rsi, [rbx+VEC_AT]
    mov rcx, [rbx+VEC_LEN]
    imul rcx, [rbx+VEC_EACH]
    rep movsb
    mov [rbx+VEC_AT], r13
    mov [rbx+VEC_CAP], r12
1:  mov rax, [rbx+VEC_LEN]
    inc qword ptr [rbx+VEC_LEN]
    imul rax, [rbx+VEC_EACH]
    add rax, [rbx+VEC_AT]
    done

# rdi: list of strings, rsi, rdx: one more
leaf vec_push_str
    push rsi
    push rdx
    push rdi
    call vec_push
    pop rdi
    pop rdx
    pop rsi
    mov [rax], rsi
    mov [rax+8], rdx
    ret
# rdi: list of quadwords, rsi: one more
leaf vec_push_q
    push rsi
    call vec_push
    pop rsi
    mov [rax], rsi
    ret
# rdi: list of strings, rsi, rdx: string → yes if it is in there
fn vec_has_str
    mov r12, rsi
    mov r13, rdx
    mov rbx, [rdi+VEC_AT]
    mov r14, [rdi+VEC_LEN]
1:  test r14, r14
    jz 2f
    inv str_eq, [rbx], [rbx+8], r12, r13
    jyes 3f
    add rbx, 16
    dec r14
    jmp 1b
2:  no
3:  yes
# The same, but adds it when it is not there yet → yes if it was added
fn vec_add_new
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call vec_has_str
    jyes 1f
    inv vec_push_str, rbx, r12, r13
    yes
1:  no

# Sorts, and leaves equal ones in their order. rdi: items, rsi: how many, rdx: bytes of one (8 or 16), rcx: compares [rdi] with [rsi]
# → eax below, at or above 0
fn sort, 6
    .set s_at, v0
    .set s_n, v1
    .set s_each, v2
    .set s_cmp, v3
    .set s_tmp, v4
    .set s_run, v5
    mov [rbp+s_at], rdi
    mov [rbp+s_n], rsi
    mov [rbp+s_each], rdx
    mov [rbp+s_cmp], rcx
    cmp rsi, 2
    jb 9f
    mov rdi, rsi
    imul rdi, rdx
    call alloc
    mov [rbp+s_tmp], rax
    mov qword ptr [rbp+s_run], 1
1:  # runs of that length are in order: merges each two
    mov rax, [rbp+s_run]
    cmp rax, [rbp+s_n]
    jae 9f
    xor r12d, r12d                  # start of the pair
2:  cmp r12, [rbp+s_n]
    jae 6f
    mov r13, r12                    # in the first
    mov r14, r12
    add r14, [rbp+s_run]            # in the second
    mov rax, [rbp+s_n]
    cmp r14, rax
    cmova r14, rax
    mov rbx, r14                    # end of the first
    mov r15, r12                    # where the next goes
3:  mov rax, rbx
    add rax, [rbp+s_run]
    cmp rax, [rbp+s_n]
    cmova rax, [rbp+s_n]            # end of the second
    cmp r13, rbx
    jae 31f
    cmp r14, rax
    jae 32f
    mov rdi, r14
    imul rdi, [rbp+s_each]
    add rdi, [rbp+s_at]
    mov rsi, r13
    imul rsi, [rbp+s_each]
    add rsi, [rbp+s_at]
    call [rbp+s_cmp]
    test eax, eax
    js 33f
32: mov rsi, r13
    inc r13
    jmp 34f
31: cmp r14, rax
    jae 5f
33: mov rsi, r14
    inc r14
34: mov rcx, [rbp+s_each]
    imul rsi, rcx
    add rsi, [rbp+s_at]
    mov rdi, r15
    imul rdi, rcx
    add rdi, [rbp+s_tmp]
    rep movsb
    inc r15
    jmp 3b
5:  mov r12, rax
    jmp 2b
6:  mov rax, [rbp+s_at]
    mov rcx, [rbp+s_tmp]
    mov [rbp+s_at], rcx
    mov [rbp+s_tmp], rax
    shl qword ptr [rbp+s_run], 1
    # (the sorted ones are in the other place now: brings them home)
    mov rdi, rax
    mov rsi, rcx
    mov rcx, [rbp+s_n]
    imul rcx, [rbp+s_each]
    rep movsb
    mov rax, [rbp+s_at]
    mov rcx, [rbp+s_tmp]
    mov [rbp+s_at], rcx
    mov [rbp+s_tmp], rax
    jmp 1b
9:  done

# Compares two strings in memory by their bytes.
leaf cmp_strs
    mov rcx, [rsi+8]
    mov rdx, [rsi]
    mov rsi, [rdi+8]
    mov rdi, [rdi]
    jmp str_cmp
# rdi: list of strings
leaf vec_sort_strs
    mov rsi, [rdi+VEC_LEN]
    mov rdi, [rdi+VEC_AT]
    mov edx, 16
    mov ecx, offset cmp_strs
    jmp sort
# rdi: sorted list of strings: each stays once
fn vec_dedup_strs
    mov rbx, rdi
    mov r12, [rbx+VEC_LEN]
    cmp r12, 2
    jb 9f
    mov r13, [rbx+VEC_AT]           # last one kept
    lea r14, [r13+16]
    dec r12
1:  test r12, r12
    jz 3f
    inv str_eq, [r13], [r13+8], [r14], [r14+8]
    jyes 2f
    add r13, 16
    mov rax, [r14]
    mov rcx, [r14+8]
    mov [r13], rax
    mov [r13+8], rcx
2:  add r14, 16
    dec r12
    jmp 1b
3:  lea rax, [r13+16]
    sub rax, [rbx+VEC_AT]
    shr rax, 4
    mov [rbx+VEC_LEN], rax
9:  done

# ---- maps from strings to a quadword ----
.set MAP_MASK, 0
.set MAP_COUNT, 8
.set MAP_SLOTS, 16
.set SLOT_KEY, 0
.set SLOT_LEN, 8
.set SLOT_HASH, 16
.set SLOT_VALUE, 24

# rdi: about how many → rax: a new map
fn map_new
    lea r12, [rdi+rdi]
    mov ebx, 16
1:  cmp rbx, r12
    jae 2f
    add rbx, rbx
    jmp 1b
2:  mov edi, 24
    call alloc
    mov r13, rax
    mov rdi, rbx
    shl rdi, 5
    call alloc
    mov [r13+MAP_SLOTS], rax
    dec rbx
    mov [r13+MAP_MASK], rbx
    mov rax, r13
    done

# rdi, rsi: string → rax: its hash, never 0
leaf hash
    mov rax, rsi
    mov r8, 0x517cc1b727220a95
1:  cmp rsi, 8
    jb 2f
    rol rax, 5
    xor rax, [rdi]
    imul rax, r8
    add rdi, 8
    sub rsi, 8
    jmp 1b
2:  test rsi, rsi
    jz 4f
    xor edx, edx
3:  shl rdx, 8
    movzx ecx, byte ptr [rdi+rsi-1]
    or rdx, rcx
    dec rsi
    jnz 3b
    rol rax, 5
    xor rax, rdx
    imul rax, r8
4:  rol rax, 26
    or rax, 1
    ret

# rdi: map, rsi, rdx: key → rax: where its value is, or 0
fn map_get
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    inv hash, r12, r13
    mov r14, rax
    mov r15, rax
1:  and r15, [rbx+MAP_MASK]
    mov rcx, r15
    shl rcx, 5
    add rcx, [rbx+MAP_SLOTS]
    mov rax, [rcx+SLOT_HASH]
    test rax, rax
    jz 3f
    cmp rax, r14
    jne 2f
    cmp r13, [rcx+SLOT_LEN]
    jne 2f
    push rcx
    push rcx
    inv str_eq, [rcx], r13, r12, r13
    pop rcx
    pop rcx
    lea rax, [rcx+SLOT_VALUE]
    jyes 4f
2:  inc r15
    jmp 1b
3:  no
4:  test rax, rax
    done

# rdi: map, rsi, rdx: key → rax: where its value is; the key is added if need be (its text has to stay). ecx: 1 if it was
fn map_put, 2
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call map_get
    mov ecx, 0                      # (the flags have to stay)
    jyes 9f
    mov rax, [rbx+MAP_COUNT]
    add rax, rax
    cmp rax, [rbx+MAP_MASK]
    jbe 3f
    # twice the room
    mov r14, [rbx+MAP_SLOTS]
    mov r15, [rbx+MAP_MASK]
    inc r15
    mov rdi, r15
    shl rdi, 6
    call alloc
    mov [rbx+MAP_SLOTS], rax
    lea rax, [r15+r15-1]
    mov [rbx+MAP_MASK], rax
1:  mov rdx, [r14+SLOT_HASH]
    test rdx, rdx
    jz 2f
    mov rdi, rbx
    call map_free_slot
    mov rcx, [r14]
    mov [rax], rcx
    mov rcx, [r14+8]
    mov [rax+8], rcx
    mov rcx, [r14+16]
    mov [rax+16], rcx
    mov rcx, [r14+24]
    mov [rax+24], rcx
2:  add r14, 32
    dec r15
    jnz 1b
3:  inc qword ptr [rbx+MAP_COUNT]
    inv hash, r12, r13
    mov r14, rax
    mov rdx, rax
    mov rdi, rbx
    call map_free_slot
    mov [rax+SLOT_KEY], r12
    mov [rax+SLOT_LEN], r13
    mov [rax+SLOT_HASH], r14
    add rax, SLOT_VALUE
    mov ecx, 1
9:  done
# rdi: map, rdx: hash → rax: a free slot for it
leaf map_free_slot
1:  and rdx, [rdi+MAP_MASK]
    mov rax, rdx
    shl rax, 5
    add rax, [rdi+MAP_SLOTS]
    cmp qword ptr [rax+SLOT_HASH], 0
    je 2f
    inc rdx
    jmp 1b
2:  ret
# rdi: map, rsi: called with the slot of each in rdi and rdx as it came in rsi
fn map_each, 1
    mov r12, [rdi+MAP_SLOTS]
    mov r13, [rdi+MAP_MASK]
    inc r13
    mov r14, rsi
    mov r15, rdx
1:  cmp qword ptr [r12+SLOT_HASH], 0
    je 2f
    mov rdi, r12
    mov rsi, r15
    call r14
2:  add r12, 32
    dec r13
    jnz 1b
    done
