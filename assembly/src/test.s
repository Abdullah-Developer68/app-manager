# For the tests in ../test: does without a window what the window does. Only works in a sandbox, where /run/box exists.
#
#     --test remove KEY [data]     --test update KEY|everything     --test check     --test scale KEY PERCENT app|screen
#     --test refresh-scales        --test decode FILE…
.include "macros.inc"

.section .bss
.balign 8
t_words: .skip VEC_SIZE
t_apps: .skip 8
t_app: .skip 8
.globl checks
checks: .skip CHK_BYTES*3
t_job: .skip JOB_BYTES

# rdi: how many words, rsi: the words → eax: status to end with
fn run_test
    mov r12, rdi
    mov r13, rsi
    lit rdi, rsi, "/run/box"
    call exists
    jyes 1f
    lit rdi, rsi, "Tests run only in the sandbox.\n"
    call die
1:  inv vec_init, "offset t_words", 16
2:  test r12, r12
    jle 3f
    mov rdi, [r13]
    call len0
    mov rdx, rax
    inv vec_push_str, "offset t_words", [r13]
    add r13, 8
    dec r12
    jmp 2b
3:  mov rbx, [t_words+VEC_AT]
    # (what it says about its progress is written to the standard output)
    mov qword ptr [t_job+JOB_PIPE], 1
    call scan
    mov [t_apps], rax
    inv checks_init, "offset checks"
    call 90f
    mov [t_app], rax
    if_is [rbx], [rbx+8], "remove", 10f
    if_is [rbx], [rbx+8], "update", 20f
    if_is [rbx], [rbx+8], "check", 30f
    if_is [rbx], [rbx+8], "scale", 40f
    if_is [rbx], [rbx+8], "refresh-scales", 50f
9:  mov eax, 2
    done

10: mov rax, [t_app]
    test rax, rax
    jz 9b
    inv plan_make, rax, [t_apps]
    jz 80f
    mov r14, rax
    xor r15d, r15d
    cmp qword ptr [t_words+VEC_LEN], 3
    jb 12f
    # the data that is ticked to begin with
    mov edi, 16
    call vec_new
    mov r15, rax
    mov rax, [r14+PLAN_DATA]
    mov r12, [rax+VEC_AT]
    mov r13, [rax+VEC_LEN]
11: test r13, r13
    jz 12f
    cmp qword ptr [r12+LEFT_SURE], 0
    je 111f
    inv vec_push_str, r15, [r12], [r12+8]
111: add r12, LEFT_BYTES
    dec r13
    jmp 11b
12: inv remove_app, [t_app], r14, r15
    jno 80f
    call sb_begin
    say_ "trashed "
    inv sb_num, [trashed]
    mov dil, 10
    call sb_char
    mov rdx, [left_behind]
    lit rdi, rsi, "left"
    call dump_list
    inv sb_flush, 1
    call sb_end
    jmp 70f

20: inv updates_load, "offset checks"
    if_is [rbx+16], [rbx+24], "everything", 21f
    mov rax, [t_app]
    test rax, rax
    jz 9b
    inv update_app, rax
    jno 80f
    jmp 70f
21: inv update_all, "offset checks"
    jno 80f
    jmp 70f

30: xor r12d, r12d
31: imul rsi, r12, CHK_BYTES
    add rsi, offset checks
    inv check_source, r12
    inc r12
    cmp r12, 3
    jb 31b
    inv updates_save, "offset checks"
    inv updates_load, "offset checks"
    inv mark_updates, [t_apps], "offset checks"
    call updates_file
    inv read_file, rax, rdx
    mov rsi, rax
    mov edi, 1
    call write_all
    # what belongs to no application
    inv update_parts, [t_apps], "offset checks"
    mov r12, [rax+VEC_AT]
    mov r13, [rax+VEC_LEN]
    call sb_begin
32: test r13, r13
    jz 33f
    mov rax, [r12]
    say_ "part "
    mov rax, [r12]
    inv sb_str, [rax+OFF_KEY], [rax+OFF_KEY+8]
    mov dil, 10
    call sb_char
    add r12, 8
    dec r13
    jmp 32b
33: inv sb_flush, 1
    call sb_end
    jmp 70f

40: mov rax, [t_app]
    test rax, rax
    jz 9b
    inv parse_num, [rbx+32], [rbx+40]
    mov r12, rax
    xor r13d, r13d
    if_is [rbx+48], [rbx+56], "app", 41f
    inc r13d
41: inv scale_set, [t_app], r12, r13
    jno 80f
    jmp 70f
50: call scale_refresh
    jno 51f
    lit rsi, rdx, "changed\n"
    mov edi, 1
    call write_all
51: jmp 70f

70: lit rsi, rdx, "done\n"
    mov edi, 1
    call write_all
    xor eax, eax
    done
80: call sb_begin
    say_ "failed "
    inv sb_num, [failure]
    say_ ": "
    inv sb_str, [error], [error+8]
    mov dil, 10
    call sb_char
    inv sb_flush, 1
    call sb_end
    mov eax, 1
    done
90: # the application that is named second
    cmp qword ptr [t_words+VEC_LEN], 2
    jb 92f
    mov rax, [t_apps]
    mov r12, [rax+VEC_AT]
    mov r13, [rax+VEC_LEN]
91: test r13, r13
    jz 92f
    mov r14, [r12]
    inv str_eq, [r14+APP_KEY], [r14+APP_KEY+8], [rbx+16], [rbx+24]
    mov rax, r14
    jyes 93f
    add r12, 8
    dec r13
    jmp 91b
92: xor eax, eax
93: ret
