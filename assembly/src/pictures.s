# The icons of the applications, drawn once at the largest size they are shown in. Drawing them takes longer than anything else about the
# list, so they are kept for the next time.
.include "macros.inc"

.set SIDE, 112                      # pixels: 56 on a screen at twice the scale

# ---- a picture that is kept: ----
.set E_BYTES, 0                     # all of it
.set E_PATHLEN, 8
.set E_CHANGED, 16                  # when its file last changed: seconds and nanoseconds
.set E_SIZE, 32
.set E_PATH, 40                     # and behind it, from the next 8 bytes on, the picture: width, height (32 bits each), pixels

.section .bss
.balign 8
pics: .skip 8                       # map: file to the picture that is kept
pics_kept: .skip 8                  # how many there are in the file
pics_asked: .skip 8                 # a process is drawing some
pstat: .skip 144
.section .rodata
.balign 8
pics_mark: .ascii "AMicons1"

# What was kept, without looking whether it still holds
fn pictures_init
    mov edi, 512
    call map_new
    mov [pics], rax
    lit rdx, rcx, "icons"
    inv join, [own_cache], [own_cache+8]
    inv map_file, rax, rdx
    test rax, rax
    jz 9f
    cmp rdx, 16
    jb 9f
    mov rbx, rax
    lea r12, [rax+rdx]
    mov rax, [pics_mark]
    cmp [rbx], rax
    jne 9f
    add rbx, 8
1:  lea rax, [rbx+E_PATH+16]
    cmp rax, r12
    ja 9f
    mov r13, [rbx+E_BYTES]
    cmp r13, E_PATH+16
    jb 9f
    mov rax, r12
    sub rax, rbx
    cmp r13, rax
    ja 9f
    # (half a file, or one that something else has written into, must not lead anywhere)
    mov rdx, [rbx+E_PATHLEN]
    cmp rdx, 4096
    ja 9f
    lea rax, [rdx+7]
    and rax, -8
    lea rax, [rax+E_PATH+8]
    cmp rax, r13
    ja 9f
    mov ecx, [rbx+rax-8]
    mov esi, [rbx+rax-4]
    cmp ecx, SIDE
    ja 9f
    cmp esi, SIDE
    ja 9f
    imul ecx, esi
    lea rax, [rax+rcx*4]
    cmp rax, r13
    ja 9f
    lea rsi, [rbx+E_PATH]
    inv map_put, [pics], , [rbx+E_PATHLEN]
    mov [rax], rbx
    inc qword ptr [pics_kept]
    add rbx, r13
    jmp 1b
9:  done
# rdi: E_… → rax: the picture in it
leaf entry_picture
    mov rax, [rdi+E_PATHLEN]
    add rax, 7
    and rax, -8
    lea rax, [rdi+rax+E_PATH]
    ret

# Gives each application its picture, if there is one by now
fn pictures_link
    mov rax, [apps]
    test rax, rax
    jz 9f
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
1:  test r12, r12
    jz 9f
    mov r13, [rbx]
    add rbx, 8
    dec r12
    mov qword ptr [r13+APP_PICTURE], 0
    cmp qword ptr [r13+APP_ICON+8], 0
    je 1b
    inv map_get, [pics], [r13+APP_ICON], [r13+APP_ICON+8]
    jz 1b
    mov rdi, [rax]
    call entry_picture
    cmp dword ptr [rax], 0
    je 1b
    mov [r13+APP_PICTURE], rax
    jmp 1b
9:  done

# Has those drawn that are missing, or whose files have changed
fn pictures_wanted
    cmp qword ptr [pics_asked], 0
    jne 9f
    cmp qword ptr [apps], 0
    je 9f
    mov qword ptr [pics_asked], 1
    inv start_task, "offset run_pictures", 0, "offset pictures_done", "offset pictures_part"
    jnz 9f
    mov qword ptr [pics_asked], 0
9:  done
# rdi: JOB_…
.section .bss
.balign 8
pics_taken: .skip 8                 # how many of its answers have been seen
fn pictures_part
    mov r12, [rdi+JOB_RESULT]
    test r12, r12
    jz 9f
    mov r13, [r12]                  # how many there are
    mov rbx, [pics_taken]
    cmp rbx, r13
    jae 9f
1:  mov r14, [r12+rbx*8+8]
    lea rsi, [r14+E_PATH]
    inv map_put, [pics], , [r14+E_PATHLEN]
    mov [rax], r14
    inc rbx
    cmp rbx, r13
    jb 1b
    mov [pics_taken], rbx
    call pictures_link
    call damage_all
9:  done
fn pictures_done
    mov rbx, rdi
    call pictures_part
    # (its memory stays when there are pictures in it)
    cmp qword ptr [pics_taken], 0
    jne 1f
    inv region_free, rbx
1:  mov qword ptr [pics_taken], 0
    mov qword ptr [pics_asked], 0
    done

# In a process of its own → rax: how many, and the place of each E_…; 0 when nothing was missing
.set AT_ONCE, 6
.set MOST_PICTURES, 4096
fn run_pictures, 12
    .set q_state, v0
    .set q_missing, v1              # list of applications
    .set q_all, v2                  # list of E_… that hold
    .set q_seen, v3
    .set q_running, v4              # six programs: the application each works for, and the program
    mov edi, 512
    call map_new
    mov [rbp+q_seen], rax
    mov edi, 8
    call vec_new
    mov [rbp+q_missing], rax
    mov edi, 8
    call vec_new
    mov [rbp+q_all], rax
    mov edi, MOST_PICTURES*8+8
    call alloc
    mov r15, rax
    mov rax, [apps]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
1:  test r12, r12
    jz 3f
    mov r13, [rbx]
    add rbx, 8
    dec r12
    cmp qword ptr [r13+APP_ICON+8], 0
    je 1b
    inv map_put, [rbp+q_seen], [r13+APP_ICON], [r13+APP_ICON+8]
    test ecx, ecx
    jz 1b                           # two applications may share one
    inv stat_path, [r13+APP_ICON], [r13+APP_ICON+8], "offset pstat"
    jno 1b
    inv map_get, [pics], [r13+APP_ICON], [r13+APP_ICON+8]
    jz 2f
    mov r14, [rax]
    mov rax, [pstat+104]
    cmp rax, [r14+E_CHANGED]
    jne 2f
    mov rax, [pstat+112]
    cmp rax, [r14+E_CHANGED+8]
    jne 2f
    mov rax, [pstat+48]
    cmp rax, [r14+E_SIZE]
    jne 2f
    inv vec_push_q, [rbp+q_all], r14
    jmp 1b
2:  inv vec_push_q, [rbp+q_missing], r13
    jmp 1b
3:  mov rax, [rbp+q_missing]
    cmp qword ptr [rax+VEC_LEN], 0
    jne 4f
    mov rax, [rbp+q_all]
    mov rax, [rax+VEC_LEN]
    cmp rax, [pics_kept]
    jne 8f
    no
4:  mov rcx, [job]
    mov [rcx+JOB_RESULT], r15
    # first those we can read
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
5:  mov r13, [rbx]
    inv read_png_file, [r13+APP_ICON], [r13+APP_ICON+8]
    jz 6f
    inv keep_picture, r13, rax, [rbp+q_all], r15
    mov qword ptr [rbx], 0
6:  add rbx, 8
    dec r12
    jnz 5b
    # the others are made into such pictures by the program of the desktop that does this for Files; several at a time
    mov rax, [rbp+q_missing]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
    lea r12, [rbx+r12*8]
7:  xor r14d, r14d
71: cmp rbx, r12
    jae 72f
    mov r13, [rbx]
    add rbx, 8
    test r13, r13
    jz 71b
    mov [running+r14*8], r13
    inv picture_begin, [r13+APP_ICON], [r13+APP_ICON+8], r14, SIDE
    mov [running+r14*8+AT_ONCE*8], rax
    inc r14d
    cmp r14d, AT_ONCE
    jb 71b
72: test r14d, r14d
    jz 8f
    xor r13d, r13d
73: inv picture_end, [running+r13*8+AT_ONCE*8], r13
    inv keep_picture, [running+r13*8], rax, [rbp+q_all], r15
    inc r13d
    cmp r13d, r14d
    jb 73b
    jmp 7b
8:  # all that hold go into the file
    mov rax, [rbp+q_all]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
    mov r14d, 8
    xor ecx, ecx
81: cmp rcx, r12
    jae 82f
    mov rax, [rbx+rcx*8]
    add r14, [rax+E_BYTES]
    inc rcx
    jmp 81b
82: mov rdi, r14
    call alloc
    mov r13, rax
    mov rcx, [pics_mark]
    mov [rax], rcx
    lea rdi, [rax+8]
83: test r12, r12
    jz 84f
    mov rsi, [rbx]
    mov rcx, [rsi+E_BYTES]
    rep movsb
    add rbx, 8
    dec r12
    jmp 83b
84: inv mkdirs, [own_cache], [own_cache+8]
    lit rdx, rcx, "icons"
    inv join, [own_cache], [own_cache+8]
    inv write_file, rax, rdx, r13, r14, 0
    mov rax, r15
    cmp qword ptr [rax], 0
    done
.section .bss
.balign 8
running: .skip AT_ONCE*16

# rdi: application, rsi: its picture or 0, rdx: list for the file, rcx: the answers: makes it small enough and adds it to both
fn keep_picture, 4
    mov r12, rdi
    mov r13, rsi
    mov [rbp+v0], rdx
    mov r15, rcx
    inv stat_path, [r12+APP_ICON], [r12+APP_ICON+8], "offset pstat"
    # its size
    xor r14d, r14d
    test r13, r13
    jz 2f
    mov r14d, [r13]
    mov eax, [r13+4]
    mov ecx, r14d
    cmp ecx, eax
    cmovb ecx, eax                  # its longer side
    cmp ecx, SIDE
    jbe 1f
    imul eax, eax, SIDE
    xor edx, edx
    div ecx
    mov esi, eax
    imul eax, r14d, SIDE
    xor edx, edx
    div ecx
    mov r14d, eax
    mov eax, esi
1:  mov ecx, 1
    test eax, eax
    cmovz eax, ecx
    test r14d, r14d
    cmovz r14d, ecx
    shl rax, 32
    or r14, rax                     # height, width
2:  mov eax, r14d
    mov rcx, r14
    shr rcx, 32
    imul eax, ecx
    mov rdi, [r12+APP_ICON+8]
    add rdi, 7
    and rdi, -8
    lea rdi, [rdi+rax*4+E_PATH+8+7]
    and rdi, -8
    mov [rbp+v1], rdi
    call alloc
    mov rbx, rax
    mov rax, [rbp+v1]
    mov [rbx+E_BYTES], rax
    mov rcx, [r12+APP_ICON+8]
    mov [rbx+E_PATHLEN], rcx
    lea rdi, [rbx+E_PATH]
    mov rsi, [r12+APP_ICON]
    rep movsb
    mov rax, [pstat+104]
    mov [rbx+E_CHANGED], rax
    mov rax, [pstat+112]
    mov [rbx+E_CHANGED+8], rax
    mov rax, [pstat+48]
    mov [rbx+E_SIZE], rax
    mov rdi, rbx
    call entry_picture
    mov [rax], r14
    test r14, r14
    jz 4f
    lea r9, [rax+8]
    lea rdi, [r13+8]
    mov esi, [r13]
    mov edx, [r13+4]
    mov ecx, r14d
    mov r8, r14
    shr r8, 32
    mov r14, rax
    call resize
    # one that shows nothing counts as none
    mov eax, [r14]
    imul eax, [r14+4]
    lea rsi, [r14+8]
3:  test dword ptr [rsi], 0xff000000
    jnz 4f
    add rsi, 4
    dec eax
    jnz 3b
    mov qword ptr [r14], 0
4:  inv vec_push_q, [rbp+v0], rbx
    mov rax, [r15]
    cmp rax, MOST_PICTURES
    jae 9f
    mov [r15+rax*8+8], rbx
    inc qword ptr [r15]
    call notify
9:  done

# rdi, rsi: file → rax: the picture in it, or 0 if it is no PNG we can read
fn read_png_file, 2
    mov r12, rdi
    mov r13, rsi
    mov qword ptr [rbp+v0], 0
    lea rdx, [rbp+v0]
    mov ecx, 8
    call read_head
    mov rax, 0x0a1a0a0d474e5089
    cmp [rbp+v0], rax
    jne 9f
    inv read_file, r12, r13
    test rax, rax
    jz 9f
    inv png_read, rax, rdx
    done
9:  no

# Has a program make a small PNG of any picture. rdi, rsi: file, rdx: a number for what is made, rcx: how long its longer side may be
# → rax: the program, for picture_end
fn picture_begin, 2
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    inv mkdirs, [own_cache], [own_cache+8]
    call argv_begin
    arg_lit "gdk-pixbuf-thumbnailer"
    arg_lit "-s"
    call sb_begin
    inv sb_num, r15
    call sb_end
    inv argv_add, rax, rdx
    arg_str r12, r13
    inv made_path, r14
    inv argv_add, rax, rdx
    call argv_end
    inv proc_start, rax, P_QUIET
    done
# rdi: number → rax, rdx: where such a picture is written to
fn made_path
    mov rbx, rdi
    call sb_begin
    inv sb_str, [own_cache], [own_cache+8]
    say_ "/made-"
    call getpid
    inv sb_num, rax
    mov dil, '-'
    call sb_char
    inv sb_num, rbx
    say_ ".png"
    call sb_end
    done
# rdi: program, rsi: number → rax: the picture, or 0
fn picture_end
    mov r12, rsi
    inv proc_finish, rdi, 20000
    inv made_path, r12
    mov r12, rax
    mov r13, rdx
    inv read_png_file, r12, r13
    mov rbx, rax
    inv unlink_path, r12, r13
    mov rax, rbx
    test rax, rax
    done
