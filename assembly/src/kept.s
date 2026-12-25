# Answers that take long to find, kept in the cache folder for as long as nothing they depend on has changed.
#
# The first line of each file is the state things were in: for every file or folder the answer comes from, when it last changed in any way,
# its size and its number. The kernel alone sets that time, so nothing can hide a change.
.include "macros.inc"

.section .bss
.balign 8
.globl unsettled
unsettled: .skip 8                  # something changed in the last moments and may do so again without its time moving on
kstat: .skip 144

# Begins a state. What state_file, state_text and sb_… add belongs to it; sb_end gives it as text.
leaf state_begin
    mov qword ptr [unsettled], 0
    call sb_begin
    lit rdi, rsi, "1 "              # (another version may write its answers in another way)
    jmp sb_str

# rdi, rsi: path
fn state_file
    mov edx, offset kstat
    call stat_path
    jyes 1f
    say_ "- "
    done
1:  call now
    dec rax
    mov rbx, [kstat+104]
    cmp rbx, rax
    jl 2f
    mov qword ptr [unsettled], 1
2:  inv sb_hex, rbx
    mov dil, '.'
    call sb_char
    inv sb_hex, [kstat+112]
    mov dil, '.'
    call sb_char
    inv sb_hex, [kstat+48]
    mov dil, '.'
    call sb_char
    inv sb_hex, [kstat+8]
    mov dil, 32
    call sb_char
    done

# rdi, rsi: name, rdx, rcx: state → rax, rdx: what was written when things were in this state, or 0
fn kept_read
    mov r12, rdx
    mov r13, rcx
    mov rdx, rdi
    mov rcx, rsi
    inv join, [own_cache], [own_cache+8]
    inv read_file, rax, rdx
    test rax, rax
    jz 9f
    mov rbx, rax
    mov r14, rdx
    inv str_starts, rbx, r14, r12, r13
    jno 9f
    cmp r14, r13
    jbe 9f
    cmp byte ptr [rbx+r13], 10
    jne 9f
    lea rax, [rbx+r13+1]
    mov rdx, r14
    sub rdx, r13
    dec rdx
    test rax, rax
    done
9:  no

# rdi, rsi: name, rdx, rcx: state, r8, r9: answer
fn kept_write, 2
    cmp qword ptr [unsettled], 0
    jne 9f
    mov r12, rdi
    mov r13, rsi
    mov r14, r8
    mov r15, r9
    mov rbx, rdx
    mov [rbp+v0], rcx
    call sb_begin
    inv sb_str, rbx, [rbp+v0]
    mov dil, 10
    call sb_char
    inv sb_str, r14, r15
    call sb_end
    mov rbx, rax
    mov r14, rdx
    inv join, [own_cache], [own_cache+8], r12, r13
    inv write_file, rax, rdx, rbx, r14, 0644
9:  done
