# What the list of applications needs to know from dpkg. Working it out takes reading every list of files dpkg has, so it is kept until dpkg
# changes something.
.include "macros.inc"

.section .bss
.balign 8
.globl commands
asked: .skip 8                      # map: paths that were asked about, and the place of the name of the package each belongs to, or 0
facts: .skip 8                      # map: those packages, and the `commands`
commands: .skip VEC_SIZE            # packages the user added to have their programs on the command line; others may be among them
dstate: .skip 16

# rdi: list of paths. Finds out about them, from what was kept if that still holds.
fn installed_init
    mov rbx, rdi
    # everything dpkg does shows here: it puts each file in the place of the one before
    call state_begin
    lit rdx, rcx, "status"
    call 80f
    lit rdx, rcx, "info"
    call 80f
    lit rdx, rcx, "diversions"
    call 80f
    call sb_begin
    inv path_parent, [dpkg_dir], [dpkg_dir+8]
    inv sb_str, rax, rdx
    say_ "/apt/extended_states"
    call sb_end
    inv state_file, rax, rdx
    lit rdi, rsi, "/var/log/installer/initial-status.gz"
    call state_file
    call sb_end
    ststr dstate, rax, rdx
    call installed_kept
    jno 1f
    inv installed_knows, rbx
    jyes 9f
1:  inv installed_new, rbx
9:  done
80: inv join, [dpkg_dir], [dpkg_dir+8]
    inv state_file, rax, rdx
    ret

# rdi: list of paths → yes if there is an answer for all of them
fn installed_knows
    mov rbx, [rdi+VEC_AT]
    mov r12, [rdi+VEC_LEN]
1:  test r12, r12
    jz 9f
    inv map_get, [asked], [rbx], [rbx+8]
    jz 8f
    add rbx, 16
    dec r12
    jmp 1b
8:  no
9:  yes

leaf installed_empty
    mov edi, 400
    call map_new
    mov [asked], rax
    mov edi, 200
    call map_new
    mov [facts], rax
    inv vec_init, "offset commands", 16
    ret

# Reads what was kept → no if there is nothing. Its lines: `o` path, package · `c` package · `f` name, version, size, time, locked, summary
fn installed_kept, 14
    call installed_empty
    lit rdi, rsi, "debian-packages"
    inv kept_read, , , [dstate], [dstate+8]
    jz 9f
    lea rdi, [rbp+v3]
    inv cursor_init, , rax
1:  lea rdi, [rbp+v3]
    call next_line
    jno 8f
    test rdx, rdx
    jz 1b
    lea rdi, [rbp+v7]
    inv cursor_init, , rax
    call 70f
    movzx ebx, byte ptr [rax]
    call 70f
    mov r12, rax
    mov r13, rdx
    cmp bl, 'c'
    je 3f
    cmp bl, 'f'
    je 4f
    call 70f
    mov r14, rax
    mov r15, rdx
    inv note_owner, r12, r13, r14, r15
    jmp 1b
3:  inv vec_push_str, "offset commands", r12, r13
    jmp 1b
4:  mov edi, FACT_BYTES
    call alloc
    mov rbx, rax
    call 70f
    ststr rbx+FACT_VERSION, rax, rdx
    call 70f
    inv parse_num, rax, rdx
    mov [rbx+FACT_SIZE], rax
    call 70f
    inv parse_num, rax, rdx
    mov rcx, -1
    cmovz rax, rcx
    mov [rbx+FACT_CHANGED], rax
    call 70f
    ststr rbx+FACT_LOCKED, rax, rdx
    call 70f
    ststr rbx+FACT_SUMMARY, rax, rdx
    inv map_put, [facts], r12, r13
    mov [rax], rbx
    jmp 1b
8:  yes
9:  no
70: lea rdi, [rbp+v7]
    mov dl, 9
    call next_part
    jnz 71f
    xor edx, edx
71: ret

# rdi, rsi: path, rdx, rcx: package, or an empty string
fn note_owner
    mov r12, rdx
    mov r13, rcx
    mov rdx, rsi
    mov rsi, rdi
    inv map_put, [asked]
    mov rbx, rax
    xor eax, eax
    test r13, r13
    jz 1f
    mov edi, 16
    call alloc
    ststr rax, r12, r13
1:  mov [rbx], rax
    done

# rdi: list of paths. Asks dpkg's files about them, and keeps the answer.
fn installed_new, 2
    mov [rbp+v0], rdi
    call installed_empty
    call deb_load
    call deb_link
    call user_commands
    mov rcx, [rax+VEC_AT]
    mov [commands+VEC_AT], rcx
    mov rcx, [rax+VEC_LEN]
    mov [commands+VEC_LEN], rcx
    mov [commands+VEC_CAP], rcx
    inv owners, [rbp+v0]
    mov [rbp+v1], rax
    call sb_begin
    mov rax, [rbp+v0]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
1:  test r12, r12
    jz 3f
    xor r13d, r13d
    xor r14d, r14d
    cmp qword ptr [rbp+v1], 0
    je 2f
    inv map_get, [rbp+v1], [rbx], [rbx+8]
    jz 2f
    mov rax, [rax]
    mov r13, [rax]
    mov r14, [rax+8]
    inv add_facts, r13, r14
2:  inv note_owner, [rbx], [rbx+8], r13, r14
    say_ "o\t"
    inv sb_str, [rbx], [rbx+8]
    mov dil, 9
    call sb_char
    inv sb_str, r13, r14
    mov dil, 10
    call sb_char
    add rbx, 16
    dec r12
    jmp 1b
3:  mov rbx, [commands+VEC_AT]
    mov r12, [commands+VEC_LEN]
4:  test r12, r12
    jz 5f
    inv add_facts, [rbx], [rbx+8]
    say_ "c\t"
    inv sb_str, [rbx], [rbx+8]
    mov dil, 10
    call sb_char
    add rbx, 16
    dec r12
    jmp 4b
5:  inv map_each, [facts], "offset write_facts"
    call sb_end
    mov r8, rax
    mov r9, rdx
    lit rdi, rsi, "debian-packages"
    inv kept_write, , , [dstate], [dstate+8]
    done
fn write_facts
    mov r12, rdi
    mov rbx, [rdi+24]
    say_ "f\t"
    inv sb_str, [r12], [r12+8]
    mov dil, 9
    call sb_char
    inv sb_str, [rbx+FACT_VERSION], [rbx+FACT_VERSION+8]
    mov dil, 9
    call sb_char
    inv sb_num, [rbx+FACT_SIZE]
    mov dil, 9
    call sb_char
    inv sb_num, [rbx+FACT_CHANGED]
    mov dil, 9
    call sb_char
    inv sb_str, [rbx+FACT_LOCKED], [rbx+FACT_LOCKED+8]
    mov dil, 9
    call sb_char
    inv sb_str, [rbx+FACT_SUMMARY], [rbx+FACT_SUMMARY+8]
    mov dil, 10
    call sb_char
    done

# rdi, rsi: an installed package: notes what the list shows of it
fn add_facts
    mov r12, rdi
    mov r13, rsi
    inv map_put, [facts], r12, r13
    test ecx, ecx
    jz 9f
    mov r14, rax
    mov edi, FACT_BYTES
    call alloc
    mov rbx, rax
    mov [r14], rbx
    inv package_get, r12, r13
    jz 9f
    mov r14, rax
    ldstr rax, rdx, r14+PKG_SUMMARY
    ststr rbx+FACT_SUMMARY, rax, rdx
    ldstr rax, rdx, r14+PKG_VERSION
    ststr rbx+FACT_VERSION, rax, rdx
    mov rax, [r14+PKG_SIZE]
    test rax, rax
    jnz 1f
    inv deb_measure, r12, r13
1:  mov [rbx+FACT_SIZE], rax
    inv deb_changed, r12, r13
    mov [rbx+FACT_CHANGED], rax
    inv removal_closure, r12, r13
    inv refusal, r12, r13, rax
    ststr rbx+FACT_LOCKED, rax, rdx
9:  done

# rdi, rsi: path → rax: the place of the name of the installed package it belongs to, or 0
fn installed_owner
    mov r12, rdi
    mov r13, rsi
    inv map_get, [asked], r12, r13
    jz 1f
    mov rax, [rax]
    test rax, rax
    jnz 9f
1:  inv twin, r12, r13
    jz 9f
    mov rsi, rax
    inv map_get, [asked]
    jz 9f
    mov rax, [rax]
    test rax, rax
9:  done
# rdi, rsi: package → rax: what is known about it
fn installed_facts
    mov rdx, rsi
    mov rsi, rdi
    inv map_get, [facts]
    jz 1f
    mov rax, [rax]
    done
1:  mov edi, FACT_BYTES
    call alloc
    done

# rdi, rsi: path → rax, rdx: `/bin/x` for `/usr/bin/x`, or 0. Since the merge of the two, packages may list either.
fn twin
    mov r12, rdi
    mov r13, rsi
    if_starts r12, r13, "/usr/", 1f
    no
1:  lea rax, [r12+4]
    lea rdx, [r13-4]
    test rax, rax
    done
