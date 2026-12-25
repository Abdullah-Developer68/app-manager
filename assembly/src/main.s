# Where the program starts.
.include "macros.inc"

.section .text._start, "ax", @progbits
.globl _start
_start:
    mov rbx, rsp                    # how many words, the words, 0, the variables
    mov rax, [rbx]
    lea rax, [rbx+rax*8+16]
    mov [env_at], rax
    call heap_init
    call env_init
    mov rdi, [rbx]
    lea rsi, [rbx+8]
    call main
    mov edi, eax
    call exit

# rdi: how many words the command has, rsi: the words
fn main
    mov r12, rdi
    mov r13, rsi
    cmp r12, 2
    jb 9f
    mov rdi, [r13+8]
    call len0
    mov rbx, rdi
    mov r14, rax
    if_is rbx, r14, "--list", 1f
    if_is rbx, r14, "--dump", 2f
    if_is rbx, r14, "--plan", 3f
    if_is rbx, r14, "--test", 4f
    if_is rbx, r14, "--updates", 5f
    if_is rbx, r14, "--draw", 6f
    if_is rbx, r14, "--keys", 8f
    if_is rbx, r14, "--version", 71f
    if_is rbx, r14, "-V", 71f
    if_is rbx, r14, "--help", 72f
    if_is rbx, r14, "-h", 72f
    cmp byte ptr [rbx], '-'
    je 73f
    # a name: the dialog for deleting that one opens at once
    ststr ask_first, rbx, r14
9:  call run_window
    done
71: lit rsi, rdx, "app-manager-asm 0.3.0\n"
    inv write_all, 1
    xor eax, eax
    done
72: inv write_all, 1, "offset usage", usage_end-usage
    xor eax, eax
    done
73: call sb_begin
    say_ "Unknown option "
    inv sb_str, rbx, r14
    say_ "\n\n"
    inv sb_str, "offset usage", usage_end-usage
    call sb_peek
    mov rsi, rax
    inv write_all, 2
    mov eax, 2
    done
1:  call list_apps
    xor eax, eax
    done
2:  call dump_apps
    xor eax, eax
    done
3:  cmp r12, 3
    jb 9b
    mov rdi, [r13+16]
    call len0
    inv dump_plans, , rax
    xor eax, eax
    done
4:  lea rsi, [r13+16]
    lea rdi, [r12-2]
    call run_test
    done
5:  call list_updates
    xor eax, eax
    done
6:  lea rsi, [r13+16]
    lea rdi, [r12-2]
    call draw_to_file
    done
8:  lea rsi, [r13+16]
    lea rdi, [r12-2]
    call list_keys
    done

.section .rodata
usage:
    .ascii "App Manager: see, update and delete the applications on this computer. Written in assembly.\n\n"
    .ascii "Usage: app-manager-asm [NAME]\n\n"
    .ascii "  NAME        open with the delete dialog for this application (its name, package or Flatpak id)\n"
    .ascii "  --version   print the version\n"
    .ascii "  --help      print this\n"
usage_end:

# rdi: a string with a zero at its end → rax: its length
leaf len0
    xor eax, eax
1:  cmp byte ptr [rdi+rax], 0
    je 2f
    inc rax
    jmp 1b
2:  ret

# Prints what the app would show. Changes nothing.
fn list_apps
    call scan
    mov r15, rax
    mov rbx, [r15+VEC_AT]
    mov r12, [r15+VEC_LEN]
    call sb_begin
1:  test r12, r12
    jz 9f
    mov r13, [rbx]
    mov rax, [r13+APP_SOURCE]
    shl eax, 4
    inv sb_pad, [source_names+rax], [source_names+rax+8], 9
    inv sb_pad, [r13+APP_NAME], [r13+APP_NAME+8], 34
    inv app_identifier, r13
    inv sb_pad, rax, rdx, 40
    call sb_begin
    cmp qword ptr [r13+APP_SIZE], -1
    je 2f
    inv sb_size, [r13+APP_SIZE]
2:  call sb_end
    mov r14, rax
    mov ecx, 9
    sub ecx, edx
    jle 4f
    push rdx
    push rcx
3:  mov dil, 32
    call sb_char
    dec dword ptr [rsp]
    jnz 3b
    pop rcx
    pop rdx
4:  inv sb_str, r14, rdx
    mov dil, 32
    call sb_char
    cmp qword ptr [r13+APP_ICON+8], 0
    jne 5f
    say_ "[no icon] "
5:  cmp qword ptr [r13+APP_CLI], 0
    je 6f
    say_ "[cli] "
6:  cmp qword ptr [r13+APP_LOCKED+8], 0
    je 7f
    say_ "[locked: "
    inv sb_str, [r13+APP_LOCKED], [r13+APP_LOCKED+8]
    say_ "] "
7:  inv sb_str, [r13+APP_NOTE], [r13+APP_NOTE+8]
    mov dil, 10
    call sb_char
    add rbx, 8
    dec r12
    jmp 1b
9:  inv sb_flush, 1
    call sb_end
    done
strs source_names, "Debian", "Flatpak", "Snap", "AppImage", "By hand"

# rdi, rsi: text, rdx: letters: adds that many of it and a space, filled up with spaces
fn sb_pad
    mov r12, rdi
    lea r13, [rdi+rsi]
    mov r14, rdx
1:  test r14, r14
    jz 3f
    cmp r12, r13
    jae 2f
    mov rdi, r12
    call utf8_get
    mov rbx, rdx
    inv sb_str, r12, rbx
    add r12, rbx
    dec r14
    jmp 1b
2:  mov dil, 32
    call sb_char
    dec r14
    jnz 2b
3:  mov dil, 32
    call sb_char
    done

# ---- for comparing with the other App Manager: everything that is known, a line each ----
.macro field label, at
    say_ "\label="
    inv sb_str, [\at], [\at+8]
    mov dil, 10
    call sb_char
.endm
.macro number label, at
    say_ "\label="
    inv sb_num, [\at]
    mov dil, 10
    call sb_char
.endm
fn dump_list                        # rdi, rsi: label, rdx: list of strings
    mov r12, rdi
    mov r13, rsi
    mov rbx, [rdx+VEC_AT]
    mov r14, [rdx+VEC_LEN]
1:  test r14, r14
    jz 9f
    inv sb_str, r12, r13
    mov dil, '='
    call sb_char
    inv sb_str, [rbx], [rbx+8]
    mov dil, 10
    call sb_char
    add rbx, 16
    dec r14
    jmp 1b
9:  done
fn dump_apps
    call scan
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
    call sb_begin
1:  test r12, r12
    jz 9f
    mov r13, [rbx]
    field "app", r13+APP_KEY
    field "name", r13+APP_NAME
    field "summary", r13+APP_SUMMARY
    field "version", r13+APP_VERSION
    number "size", r13+APP_SIZE
    number "changed", r13+APP_CHANGED
    field "icon", r13+APP_ICON
    number "cli", r13+APP_CLI
    number "scalable", r13+APP_SCALABLE
    number "percent", r13+APP_PERCENT
    field "locked", r13+APP_LOCKED
    field "note", r13+APP_NOTE
    lit rdi, rsi, "launcher"
    lea rdx, [r13+APP_LAUNCHERS]
    call dump_list
    lit rdi, rsi, "program"
    lea rdx, [r13+APP_PROGRAMS]
    call dump_list
    lit rdi, rsi, "token"
    lea rdx, [r13+APP_TOKENS]
    call dump_list
    lit rdi, rsi, "file"
    lea rdx, [r13+APP_FILES]
    call dump_list
    add rbx, 8
    dec r12
    jmp 1b
9:  inv sb_flush, 1
    call sb_end
    done
# rdi, rsi: key, or `all`
fn dump_plans, 2
    mov [rbp+v0], rdi
    mov [rbp+v1], rsi
    call scan
    mov r15, rax
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
1:  test r12, r12
    jz 9f
    mov r13, [rbx]
    if_is [rbp+v0], [rbp+v1], "all", 2f
    inv str_eq, [r13+APP_KEY], [r13+APP_KEY+8], [rbp+v0], [rbp+v1]
    jno 8f
2:  call sb_begin
    field "app", r13+APP_KEY
    inv plan_make, r13, r15
    mov r14, rax
    jnz 3f
    field "refused", error
    jmp 7f
3:  lit rdi, rsi, "also"
    mov rdx, [r14+PLAN_ALSO]
    call dump_list
    lit rdi, rsi, "remove"
    mov rdx, [r14+PLAN_REMOVE]
    call dump_list
    lit rdi, rsi, "install"
    mov rdx, [r14+PLAN_INSTALL]
    call dump_list
    lit rdi, rsi, "file"
    mov rdx, [r14+PLAN_FILES]
    call dump_list
    lit rdi, rsi, "system"
    mov rdx, [r14+PLAN_SYSTEM]
    call dump_list
    number "purges", r14+PLAN_PURGES
    number "running", r14+PLAN_RUNNING
    mov rax, [r14+PLAN_DATA]
    mov r13, [rax+VEC_AT]
    mov r14, [rax+VEC_LEN]
4:  test r14, r14
    jz 7f
    say_ "data="
    inv sb_num, [r13+LEFT_SURE]
    mov dil, 32
    call sb_char
    inv sb_str, [r13], [r13+8]
    say_ " | "
    inv sb_str, [r13+LEFT_NOTE], [r13+LEFT_NOTE+8]
    mov dil, 10
    call sb_char
    add r13, LEFT_BYTES
    dec r14
    jmp 4b
7:  inv sb_flush, 1
    call sb_end
8:  add rbx, 8
    dec r12
    jmp 1b
9:  done

# Asks every source what is new and prints it. Installs nothing.
fn list_updates
    call sb_begin
    inv checks_init, "offset checks"
    xor r12d, r12d
    mov ebx, offset checks
1:  inv check_source, r12, rbx
    mov r13, [rbx+CHK_OFFERS+VEC_AT]
    mov r14, [rbx+CHK_OFFERS+VEC_LEN]
2:  test r14, r14
    jz 3f
    field "offer", r13+OFF_KEY
    field "name", r13+OFF_NAME
    field "old", r13+OFF_OLD
    field "new", r13+OFF_NEW
    number "download", r13+OFF_DOWNLOAD
    add r13, OFF_BYTES
    dec r14
    jmp 2b
3:  lit rdi, rsi, "held"
    lea rdx, [rbx+CHK_HELD]
    call dump_list
    lit rdi, rsi, "orphan"
    lea rdx, [rbx+CHK_ORPHANS]
    call dump_list
    field "problem", rbx+CHK_PROBLEM
    add rbx, CHK_BYTES
    inc r12
    cmp r12, 3
    jb 1b
    inv sb_flush, 1
    call sb_end
    done
