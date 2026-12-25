# What the window has others do: finding the applications, asking what is new, deleting and updating. And what it says at the end.
.include "macros.inc"
.include "ui.inc"

.section .bss
.balign 8
.globl works, work_count, working, quit, close_when_done, ask_first, updates_at, scan_number, dlg_serial
works: .skip WORKS*W_BYTES
work_count: .skip 8                 # under way or waiting
work_order: .skip 8
working: .skip 8                    # the one that is under way
scan_number: .skip 8                # counts what makes earlier lists out of date
apps_region: .skip 8                # the memory the list is in
check_region: .skip 8*3             # and what the sources said
quit: .skip 8
close_when_done: .skip 8            # the window was closed while something was under way: it is only put away until that has ended
ask_first: .skip 16                 # the application named on the command line, asked about once the list is there
updates_at: .skip 8                 # when to look for updates, 0: not planned
notice_number: .skip 8
dlg_serial: .skip 8
dlg_job: .skip 8

# ---- the list ----
.set LOUD, 1<<32                    # everybody can see that it is being looked for
fn run_scan
    call scan
    done
# F5: looks for the applications again
fn rescan
    cmp qword ptr [loading], 0
    jne 9f
    mov qword ptr [loading], 1
    inc qword ptr [scan_number]
    mov rsi, LOUD
    or rsi, [scan_number]
    xor ecx, ecx
    inv start_task, "offset run_scan", , "offset scan_done"
    jnz 1f
    mov qword ptr [loading], 0
1:  call damage_all
9:  done
fn rescan_quietly
    inc qword ptr [scan_number]
    xor ecx, ecx
    inv start_task, "offset run_scan", [scan_number], "offset scan_done"
    done
# rdi: JOB_…, rsi: which scan it was
fn scan_done
    mov rbx, rdi
    mov r12, rsi
    mov eax, r12d
    cmp rax, [scan_number]
    jne 5f
    cmp qword ptr [rbx+JOB_OK], 0
    je 5f
    bt r12, 32
    jc 1f
    # (a removal that began meanwhile makes this list old; its own scan is on the way)
    cmp qword ptr [working], 0
    jne 5f
1:  mov rdi, rbx
    call adopt
    bt r12, 32
    jnc 9f
    mov qword ptr [loading], 0
    call answer_question
    jmp 9f
5:  bt r12, 32
    jnc 6f
    mov qword ptr [loading], 0
6:  inv region_free, rbx
    call damage_all
9:  done
# rdi: JOB_… with a new list
fn adopt, 4
    mov rbx, rdi
    mov r12, [rbx+JOB_RESULT]
    # what the keyboard and the pointer are on belongs to the old one
    lea rdi, [focus+8]
    mov rsi, r12
    call 50f
    mov qword ptr [hot], 0
    mov qword ptr [down], 0
    mov qword ptr [zone_count], 0
    mov [apps], r12
    inv region_later, [apps_region]
    mov [apps_region], rbx
    inv mark_updates, r12, "offset checks"
    inv update_parts, r12, "offset checks"
    mov [parts], rax
    call pictures_link
    # is the one that was selected still there?
    cmp qword ptr [sel_key+8], 0
    je 1f
    inv app_by_key, [sel_key], [sel_key+8]
    jnz 1f
    call select_none
1:  call update_rows
    call damage_all
    call pictures_wanted
    done
50: # rdi: place of an argument, rsi: new list: if it is an application of the old one, it becomes the same one of the new
    mov rax, [rdi]
    mov rcx, rax
    shl rcx, 16
    shr rcx, 16
    mov rdx, [apps_region]
    test rdx, rdx
    jz 59f
    cmp rcx, rdx
    jb 59f
    mov r8, 0x100000000
    add rdx, r8
    cmp rcx, rdx
    jae 59f
    mov r13, rdi
    mov r14, rcx
    mov r15, rax
    sub r15, rcx                    # the choice, in its upper bits
    push qword ptr [apps]
    mov [apps], rsi
    mov rax, [r14+APP_KEY]
    inv app_by_key, rax, [r14+APP_KEY+8]
    pop qword ptr [apps]
    lea rcx, [rax+r15]
    mov [r13], rcx
    test rax, rax
    jnz 59f
    mov qword ptr [r13-8], 0
    mov qword ptr [r13], 0
59: ret
# The application named on the command line
fn answer_question
    cmp qword ptr [ask_first+8], 0
    je 9f
    xor r15d, r15d                  # first by its identifier, then by its name
1:  mov rax, [apps]
    mov r12, [rax+VEC_AT]
    mov r13, [rax+VEC_LEN]
2:  test r13, r13
    jz 4f
    mov rbx, [r12]
    test r15d, r15d
    jnz 3f
    inv app_identifier, rbx
    mov rdi, rax
    mov rsi, rdx
    inv str_eq, , , [ask_first], [ask_first+8]
    jyes 6f
    jmp 31f
3:  inv str_eq_nocase, [rbx+APP_NAME], [rbx+APP_NAME+8], [ask_first], [ask_first+8]
    jyes 6f
31: add r12, 8
    dec r13
    jmp 2b
4:  inc r15d
    cmp r15d, 2
    jb 1b
    call sb_begin
    say_ "There is no application called “"
    inv sb_str, [ask_first], [ask_first+8]
    say_ "”."
    call sb_peek
    mov rcx, rdx
    mov rdx, rax
    mov r8d, 1
    xor r9d, r9d
    lit rdi, rsi, "Not installed"
    call notify_user
    jmp 8f
6:  inv select, rbx
    call reveal_selected
    inv ask, rbx
8:  mov qword ptr [ask_first+8], 0
9:  done

# ---- which one is selected ----
.section .bss
sel_text: .skip 1024                # (the application it is from may be gone)
# rdi: application
fn select
    mov rsi, [rdi+APP_KEY]
    mov rcx, [rdi+APP_KEY+8]
    mov eax, 1024
    cmp rcx, rax
    cmova rcx, rax
    mov [sel_key+8], rcx
    mov edi, offset sel_text
    mov [sel_key], rdi
    rep movsb
    mov qword ptr [details_scroll], 0
    call damage_all
    done
leaf select_none
    mov qword ptr [sel_key+8], 0
    mov qword ptr [details_scroll], 0
    jmp damage_all
# → rax: its row, or -1
fn selected_row
    xor ebx, ebx
    cmp qword ptr [sel_key+8], 0
    je 8f
1:  cmp rbx, [row_count]
    jae 8f
    mov rdi, [rows+rbx*8]
    call is_selected
    jyes 9f
    inc rbx
    jmp 1b
8:  mov rbx, -1
9:  mov rax, rbx
    done
# Moves the list so that the selected row is in its middle
fn reveal_selected
    call selected_row
    test rax, rax
    js 9f
    movsxd rcx, dword ptr [row_h]
    imul rax, rcx
    neg ecx
    add ecx, [page+12]
    sub ecx, 32*U
    sar ecx, 1
    sub rax, rcx
    mov ecx, 0
    cmovs rax, rcx
    mov [scroll], rax               # (as far as it can go, see list_rows)
9:  done
# The arrow keys. edi: -1 or 1
fn step_selected
    mov ebx, edi
    cmp qword ptr [row_count], 0
    je 9f
    cmp qword ptr [on_settings], 0
    jne 9f
    call selected_row
    xor r12d, r12d
    test rax, rax
    js 1f
    movsxd r12, ebx
    add r12, rax
    mov ecx, 0
    cmovs r12, rcx
    mov rcx, [row_count]
    dec rcx
    cmp r12, rcx
    cmovg r12, rcx
1:  inv select, [rows+r12*8]
    # as little as it takes to see it
    movsxd rax, dword ptr [row_h]
    imul rax, r12
    cmp [scroll], rax
    jle 2f
    mov [scroll], rax
2:  movsxd rcx, dword ptr [row_h]
    lea rax, [rax+rcx+44*U]
    mov ecx, [page+12]
    sub rax, rcx
    cmp [scroll], rax
    jge 9f
    mov [scroll], rax
9:  done

# ---- deleting and updating, one after the other: apt allows no more ----
# rdi: application → rax: what is being done with it, or 0
fn work_for
    mov r12, [rdi+APP_KEY]
    mov r13, [rdi+APP_KEY+8]
    cmp qword ptr [work_count], 0
    je 9f
    mov ebx, offset works
1:  mov rax, [rbx+W_KIND]
    test eax, eax
    jz 2f
    cmp eax, W_ALL
    je 2f
    inv str_eq, [rbx+W_KEY], [rbx+W_KEY+8], r12, r13
    jyes 3f
2:  add rbx, W_BYTES
    cmp rbx, offset works+WORKS*W_BYTES
    jb 1b
9:  no
3:  mov rax, rbx
    test rax, rax
    done
# edi: W_… → rax: the first of that kind, or 0
leaf work_of_kind
    mov eax, offset works
1:  cmp [rax+W_KIND], rdi
    je 9f
    add rax, W_BYTES
    cmp rax, offset works+WORKS*W_BYTES
    jb 1b
    xor eax, eax
9:  ret
# → rax: the one that is under way, or 0
leaf works_running
    mov rax, [working]
    ret
leaf works_waiting
    mov rax, [work_count]
    cmp qword ptr [working], 0
    je 1f
    dec rax
1:  ret
# rdi: W_… → yes if it can be broken off
leaf work_can_stop
    xor eax, eax
    cmp qword ptr [rdi+W_KIND], W_DELETE
    je 1f
    mov rcx, [rdi+W_JOB]
    test rcx, rcx
    jz 1f
    cmp qword ptr [rcx+JOB_STOP], 0
    jne 1f
    mov rax, [rcx+JOB_CANSTOP]
1:  test rax, rax
    ret
# → rax: how far it is, in tenths of a percent, or -1
leaf work_percent
    mov rax, -1
    mov rcx, [rdi+W_JOB]
    test rcx, rcx
    jz 1f
    cmp qword ptr [rcx+JOB_STOP], 0
    jne 1f                          # (what still comes after it was stopped is of no interest)
    cmp qword ptr [rcx+JOB_STEP+8], 0
    je 1f
    mov rax, [rcx+JOB_PERCENT]
1:  ret
# → rax, rdx: what it is at
leaf work_step
    mov rcx, [rdi+W_JOB]
    test rcx, rcx
    jz 1f
    cmp qword ptr [rcx+JOB_STOP], 0
    jne 2f
    mov rax, [rcx+JOB_STEP]
    mov rdx, [rcx+JOB_STEP+8]
    test rax, rax
    jz 1f
    test rdx, rdx
    jz 1f
    ret
1:  lit rax, rdx, "Waiting"
    ret
2:  lit rax, rdx, "Stopping"
    ret

# rdi: W_…, rsi: application or 0, rdx: plan, rcx: list of the data that goes too, or 0
fn enqueue, 2
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    test r13, r13
    jz 1f
    inv work_for, r13
    jmp 2f
1:  mov edi, W_ALL
    call work_of_kind
2:  test rax, rax
    jnz 9f
    xor edi, edi
    call work_of_kind               # a free place
    test rax, rax
    jz 9f
    mov rbx, rax
    mov [rbx+W_KIND], r12
    mov [rbx+W_APP], r13
    mov [rbx+W_PLAN], r14
    mov [rbx+W_TICKED], r15
    mov qword ptr [rbx+W_JOB], 0
    inc qword ptr [work_order]
    mov rax, [work_order]
    mov [rbx+W_ORDER], rax
    test r13, r13
    jz 3f
    mov rax, [r13+APP_KEY]
    mov [rbx+W_KEY], rax
    mov rax, [r13+APP_KEY+8]
    mov [rbx+W_KEY+8], rax
3:  inc qword ptr [work_count]
    call next_work
    call damage_all
9:  done
fn next_work
    cmp qword ptr [working], 0
    jne 9f
    xor ebx, ebx
    mov eax, offset works
1:  cmp qword ptr [rax+W_KIND], 0
    je 2f
    test rbx, rbx
    jz 11f
    mov rcx, [rax+W_ORDER]
    cmp rcx, [rbx+W_ORDER]
    ja 2f
11: mov rbx, rax
2:  add rax, W_BYTES
    cmp rax, offset works+WORKS*W_BYTES
    jb 1b
    test rbx, rbx
    jz 9f
    mov [working], rbx
    inv start_task, "offset run_work", rbx, "offset work_done", "offset work_news"
    mov [rbx+W_JOB], rax
    jnz 9f
    # (there is no memory or no process left)
    mov qword ptr [no_job+JOB_OK], 0
    mov qword ptr [no_job+JOB_FAILURE], FAILED
    lit rax, rdx, "The computer has no room for another process now."
    ststr no_job+JOB_ERROR, rax, rdx
    inv work_done, "offset no_job", rbx
9:  done
.section .bss
.balign 8
no_job: .skip JOB_BYTES
leaf work_news
    jmp damage_all

# In a process of its own. rdi: W_…
fn run_work
    mov rbx, rdi
    cmp qword ptr [rbx+W_KIND], W_DELETE
    je 1f
    cmp qword ptr [rbx+W_KIND], W_ALL
    je 3f
    inv update_app, [rbx+W_APP]
    jno 9f
    inv is_running, [rbx+W_APP]     # it was open meanwhile, and still is the old one
    test rax, rax
    mov eax, 1
    jz 8f
    mov eax, 2
    jmp 8f
3:  inv update_all, "offset checks"
    jno 9f
    mov eax, 1
8:  test rax, rax
    done
1:  inv remove_app, [rbx+W_APP], [rbx+W_PLAN], [rbx+W_TICKED]
    jno 9f
    # how much went to the Trash, and what could not be moved
    call sb_begin
    mov rax, [left_behind]
    mov r12, [rax+VEC_AT]
    mov r13, [rax+VEC_LEN]
2:  test r13, r13
    jz 25f
    call sb_len
    test rax, rax
    jz 21f
    say_ "; "
21: inv sb_str, [r12], [r12+8]
    add r12, 16
    dec r13
    jmp 2b
25: call sb_end
    mov r12, rax
    mov r13, rdx
    mov edi, 24
    call alloc
    mov rcx, [trashed]
    mov [rax], rcx
    mov [rax+8], r12
    mov [rax+16], r13
    jmp 8b
9:  no

# rdi: JOB_…, rsi: W_…
fn work_done, 4
    mov r12, rdi
    mov rbx, rsi
    mov qword ptr [working], 0
    mov r13, [rbx+W_KIND]
    mov r14, [rbx+W_APP]
    mov qword ptr [rbx+W_KIND], 0   # its place is free again
    dec qword ptr [work_count]
    xor r15d, r15d                  # it failed
    cmp qword ptr [r12+JOB_OK], 0
    jne 1f
    cmp qword ptr [r12+JOB_FAILURE], FAILED
    jne 1f
    inc r15d
1:  cmp r13, W_DELETE
    jne 2f
    inv deleted, r14, r12
    jmp 3f
2:  inv updated, r14, r12
3:  cmp r12, offset no_job
    je 31f
    inv region_later, r12
31: cmp qword ptr [close_when_done], 0
    je 5f
    test r15d, r15d
    jnz 4f
    cmp qword ptr [work_count], 0
    jne 5f
    mov qword ptr [quit], 1
    jmp 5f
4:  # something went wrong: that has to be read before the window goes
    mov qword ptr [close_when_done], 0
    call window_back
5:  cmp qword ptr [work_count], 0
    jne 6f
    call rescan_quietly
    jmp 7f
6:  call next_work
7:  call damage_all
    done

# rdi: application, rsi: JOB_…
fn deleted, 4
    mov rbx, rdi
    mov r12, rsi
    cmp qword ptr [r12+JOB_OK], 0
    je 6f
    # gone from the list at once; the scan that follows confirms it
    mov rax, [apps]
    mov rsi, [rax+VEC_AT]
    mov rcx, [rax+VEC_LEN]
    mov r13, rax
    xor r14d, r14d
    lea r15, [rsi+rcx*8]
1:  cmp rsi, r15
    jae 2f
    mov [rbp+v0], rsi
    mov rax, [rsi]
    inv str_eq, [rax+APP_KEY], [rax+APP_KEY+8], [rbx+APP_KEY], [rbx+APP_KEY+8]
    mov rsi, [rbp+v0]
    lea rsi, [rsi+8]
    jnz 1b
    mov rax, [rsi-8]
    mov rcx, [r13+VEC_AT]
    mov [rcx+r14*8], rax
    inc r14
    jmp 1b
2:  mov [r13+VEC_LEN], r14
    mov qword ptr [zone_count], 0
    mov rdi, rbx
    call is_selected
    jno 3f
    call select_none
3:  call update_rows
    mov r14, [r12+JOB_RESULT]
    call sb_begin
    cmp qword ptr [r14], 0
    je 4f
    inv sb_size, [r14]
    say_ " of data is in the Trash."
4:  cmp qword ptr [r14+16], 0
    je 5f
    cmp qword ptr [r14], 0
    je 41f
    mov dil, 32
    call sb_char
41: say_ "Could not be moved: "
    inv sb_str, [r14+8], [r14+16]
5:  call sb_end
    mov r13, rax
    mov r15, rdx
    call sb_begin
    inv sb_str, [rbx+APP_NAME], [rbx+APP_NAME+8]
    say_ " was deleted"
    xor r8d, r8d
    cmp qword ptr [r14+16], 0
    setne r8b
    xor r9d, r9d
    cmp qword ptr [r14], 0
    setne r9b
    cmp qword ptr [rbx+APP_SOURCE], APPIMAGE
    jb 51f
    mov r9d, 1
51: mov [rbp+v1], r8
    mov [rbp+v2], r9
    call sb_end
    inv notify_user, rax, rdx, r13, r15, [rbp+v1], [rbp+v2]
    done
6:  lit r13, r15, "The password prompt was closed. Nothing has changed."
    cmp qword ptr [r12+JOB_FAILURE], FAILED
    jne 7f
    ldstr r13, r15, r12+JOB_ERROR
7:  call sb_begin
    inv sb_str, [rbx+APP_NAME], [rbx+APP_NAME+8]
    say_ " was not deleted"
    call sb_end
    inv notify_user, rax, rdx, r13, r15, 1, 0
    done

# After an update. rdi: application, or 0 for everything; rsi: JOB_…
fn updated, 6
    mov rbx, rdi
    mov r12, rsi
    # which sources have to be asked again
    test rbx, rbx
    jz 1f
    mov rcx, [rbx+APP_SOURCE]
    mov eax, 1
    shl eax, cl
    jmp 2f
1:  xor eax, eax
    cmp qword ptr [checks+CHK_OFFERS+VEC_LEN], 0
    je 11f
    or eax, 1
11: cmp qword ptr [checks+CHK_BYTES+CHK_OFFERS+VEC_LEN], 0
    je 12f
    or eax, 2
12: cmp qword ptr [checks+2*CHK_BYTES+CHK_OFFERS+VEC_LEN], 0
    je 2f
    or eax, 4
2:  mov [rbp+v0], rax
    call offers_count
    mov [rbp+v1], rax
    call look_restart
    cmp qword ptr [r12+JOB_OK], 0
    je 6f
    # what was just installed is not on offer any more, even before the sources have been asked again
    mov rdi, rbx
    call forget_offers
    call sb_begin
    cmp qword ptr [restart], 0
    je 3f
    say_ "Restart the computer to finish."
3:  cmp qword ptr [r12+JOB_RESULT], 2
    jne 4f
    cmp qword ptr [restart], 0
    je 31f
    mov dil, 32
    call sb_char
31: say_ "It is open: close it and start it again to get the new version."
4:  call sb_end
    mov r13, rax
    mov r14, rdx
    call sb_begin
    test rbx, rbx
    jz 41f
    inv sb_str, [rbx+APP_NAME], [rbx+APP_NAME+8]
    say_ " was updated"
    jmp 5f
41: cmp qword ptr [rbp+v1], 1
    jne 42f
    say_ "1 update was installed"
    jmp 5f
42: inv sb_num, [rbp+v1]
    say_ " updates were installed"
5:  call sb_end
    inv notify_user, rax, rdx, r13, r14, 0, 0
    jmp 9f
6:  cmp qword ptr [r12+JOB_FAILURE], STOPPED
    jne 7f
    lit rdx, rcx, "Nothing has changed."
    test rbx, rbx
    jnz 61f
    lit rdx, rcx, "What was finished before that stays updated."
61: lit rdi, rsi, "The update was stopped"
    xor r8d, r8d
    xor r9d, r9d
    call notify_user
    jmp 9f
7:  ldstr r13, r14, r12+JOB_ERROR
    cmp qword ptr [r12+JOB_FAILURE], NOT_ALLOWED
    jne 71f
    lit r13, r14, "The password prompt was closed. Nothing has changed."
71: test rbx, rbx
    jz 72f
    call sb_begin
    inv sb_str, [rbx+APP_NAME], [rbx+APP_NAME+8]
    say_ " was not updated"
    call sb_end
    jmp 8f
72: lit rax, rdx, "Nothing was updated"
    cmp qword ptr [r12+JOB_FAILURE], NOT_ALLOWED
    je 8f
    lit rax, rdx, "Not everything was updated"
8:  inv notify_user, rax, rdx, r13, r14, 1, 0
9:  mov rdi, [rbp+v0]
    xor esi, esi
    call look_for_updates
    done
# Some updates, such as those of the kernel, count from the next start of the computer.
fn look_restart
    lit rdi, rsi, "/run/reboot-required"
    call exists
    mov [restart], rax
    done

# ---- what is new ----
# rdi: which sources, a bit each, esi: 1 to get new package lists for apt first
fn look_for_updates
    mov r12, rdi
    mov r13d, esi
    xor ebx, ebx
1:  bt r12, rbx
    jnc 4f
    # The question that is running may be from before something was installed, and a second one next to it could read package lists that are
    # just being replaced. So it is asked again afterwards.
    mov rax, [asking+rbx*8]
    test rax, rax
    jz 2f
    lea ecx, [r13+2]
    cmp rax, rcx
    cmovb rax, rcx
    mov [asking+rbx*8], rax
    jmp 4f
2:  mov qword ptr [asking+rbx*8], 1
    mov eax, r13d
    shl eax, 8
    lea rsi, [rax+rbx]
    xor ecx, ecx
    inv start_task, "offset run_check", , "offset check_done"
    jnz 4f
    mov qword ptr [asking+rbx*8], 0
4:  inc ebx
    cmp ebx, 3
    jb 1b
    call damage_all
    done
# rdi: source, and 256 for new package lists
fn run_check
    movzx r12d, dil
    mov r13d, edi
    shr r13d, 8
    xor r14d, r14d
    xor r15d, r15d
    test r13d, r13d
    jz 1f
    cmp r12d, DEBIAN
    jne 1f
    call refresh_lists
    jyes 1f
    cmp qword ptr [failure], FAILED
    jne 1f
    ldstr r14, r15, error
1:  mov edi, CHK_BYTES*3
    call alloc
    mov rbx, rax
    inv checks_init, rbx
    inv check_source, r12, rbx
    cmp qword ptr [rbx+CHK_PROBLEM+8], 0
    jne 2f
    ststr rbx+CHK_PROBLEM, r14, r15
2:  mov rax, rbx
    test rax, rax
    done
# rdi: JOB_…, rsi: as run_check got it
fn check_done
    mov rbx, rdi
    movzx r12d, sil
    mov rax, [asking+r12*8]
    mov qword ptr [asking+r12*8], 0
    cmp rax, 1
    je 1f
    # once more
    mov r13, rax
    inv region_free, rbx
    mov eax, 1
    mov ecx, r12d
    shl eax, cl
    mov edi, eax
    xor esi, esi
    cmp r13, 3
    sete sil
    call look_for_updates
    done
1:  mov r13, [rbx+JOB_RESULT]
    test r13, r13
    jz 8f
    imul r14, r12, CHK_BYTES
    add r14, offset checks
    # An answer that is only a problem does not make what was known untrue.
    cmp qword ptr [r14+CHK_KNOWN], 0
    je 2f
    cmp qword ptr [r13+CHK_PROBLEM+8], 0
    je 2f
    cmp qword ptr [r13+CHK_OFFERS+VEC_LEN], 0
    jne 2f
    inv dup, [r13+CHK_PROBLEM], [r13+CHK_PROBLEM+8]
    ststr r14+CHK_PROBLEM, rax, rdx
    inv region_free, rbx
    jmp 3f
2:  mov rdi, r14
    mov rsi, r13
    mov ecx, CHK_BYTES/8
    rep movsq
    inv region_later, [check_region+r12*8]
    mov [check_region+r12*8], rbx
3:  call found_changed
    done
8:  inv region_free, rbx
    call damage_all
    done
# Brings the list and the saved copy in line with what is known
fn found_changed
    inv updates_save, "offset checks"
    cmp qword ptr [apps], 0
    je 9f
    inv mark_updates, [apps], "offset checks"
    inv update_parts, [apps], "offset checks"
    mov [parts], rax
    call update_rows
9:  call damage_all
    done
# rdi: application that was updated, or 0 for all
fn forget_offers
    mov rbx, rdi
    mov r12d, offset checks+CHK_OFFERS
    mov r15d, 3
1:  test rbx, rbx
    jnz 2f
    mov qword ptr [r12+VEC_LEN], 0
    jmp 5f
2:  mov r13, [r12+VEC_AT]
    mov r14, [r12+VEC_LEN]
3:  test r14, r14
    jz 5f
    inv str_eq, [r13+OFF_KEY], [r13+OFF_KEY+8], [rbx+APP_KEY], [rbx+APP_KEY+8]
    jyes 4f
    add r13, OFF_BYTES
    dec r14
    jmp 3b
4:  # those behind it move up
    lea rsi, [r13+OFF_BYTES]
    mov rdi, r13
    dec r14
    imul rcx, r14, OFF_BYTES/8
    rep movsq
    dec qword ptr [r12+VEC_LEN]
5:  add r12, CHK_BYTES
    dec r15d
    jnz 1b
    call found_changed
    done
# Shortly after the start, for the sources whose last answer is old
fn updates_soon
    mov qword ptr [updates_at], 0
    xor ebx, ebx
    xor r12d, r12d
1:  imul rdi, rbx, CHK_BYTES
    add rdi, offset checks
    call overdue
    jno 2f
    cmp qword ptr [asking+rbx*8], 0
    jne 2f
    bts r12, rbx
2:  inc ebx
    cmp ebx, 3
    jb 1b
    test r12, r12
    jz 9f
    inv look_for_updates, r12, 0
9:  done

# ---- the scale ----
# rdi: application, esi: percent or 0, edx: how far it reaches
fn change_scale
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    cmp [rbx+APP_PERCENT], r12
    jne 1f
    test r12, r12
    jz 9f
    cmp [rbx+APP_REACH], r13
    je 9f
1:  inv scale_set, rbx, r12, r13
    jyes 2f
    call sb_begin
    say_ "The scale of "
    inv sb_str, [rbx+APP_NAME], [rbx+APP_NAME+8]
    say_ " was not changed"
    call sb_end
    inv notify_user, rax, rdx, [error], [error+8], 1, 0
    jmp 9f
2:  mov [rbx+APP_PERCENT], r12
    mov [rbx+APP_REACH], r13
    # GNOME only reads changed launchers five seconds after the change; until then its menu starts the application as before.
    call ticks
    add rax, 5600
    mov [settles], rax
    call update_rows
    call damage_all
    # the application may have another launcher now, which has to go with it one day
    call rescan_quietly
9:  done
# Launchers made for a scale are copies: the originals may have been updated or removed since.
fn refresh_scales
    xor ecx, ecx
    inv start_task, "offset run_scales", 0, "offset scales_done"
    done
fn run_scales
    call scale_refresh
    done
fn scales_done
    mov rbx, rdi
    mov r12, [rbx+JOB_OK]
    inv region_free, rbx
    test r12, r12
    jz 9f
    call rescan_quietly
9:  done

# ---- the dialog ----
# rdi: the application to be deleted
fn ask
    mov rbx, rdi
    inv work_for, rbx
    test rax, rax
    jnz 9f
    call dialog_drop
    mov qword ptr [dialog_open], 1
    mov [dlg_app], rbx
    mov qword ptr [dlg_state], 0
    mov qword ptr [dlg_scroll], 0
    mov eax, [pref_data]
    mov [dlg_data], rax
    movups xmm0, [focus]
    movups [focus_before], xmm0
    mov qword ptr [focus], 0
    inc qword ptr [dlg_serial]
    # (which application is needed too: another one may be asked about by then)
    mov [run_plan_app], rbx
    inv start_task, "offset run_plan", [dlg_serial], "offset plan_done", "offset plan_part"
    mov [dlg_job], rax
    call damage_all
9:  done
.section .bss
.balign 16
focus_before: .skip 16
run_plan_app: .skip 8
.globl focus_before
fn run_plan
    inv plan_make, [run_plan_app], [apps]
    jz 9f
    mov rbx, rax
    mov rcx, [job]
    mov [rcx+JOB_RESULT], rbx
    mov qword ptr [rcx+JOB_HALF], 1
    call notify
    # How large each folder is, after the dialog can be used already: some hold a million files.
    mov rax, [rbx+PLAN_DATA]
    mov r12, [rax+VEC_AT]
    mov r13, [rax+VEC_LEN]
1:  test r13, r13
    jz 2f
    inv disk_usage, [r12+LEFT_PATH], [r12+LEFT_PATH+8]
    mov [r12+LEFT_SIZE], rax
    call notify
    add r12, LEFT_BYTES
    dec r13
    jmp 1b
2:  mov rax, rbx
    test rax, rax
    done
9:  no
# rdi: JOB_…, rsi: which question it belongs to
fn plan_part
    mov rbx, rdi
    cmp [dlg_serial], rsi
    jne 9f
    cmp qword ptr [dialog_open], 0
    je 9f
    cmp qword ptr [rbx+JOB_HALF], 0
    je 9f
    cmp qword ptr [dlg_state], 0
    jne 8f
    mov r12, [rbx+JOB_RESULT]
    mov [dlg_plan], r12
    mov qword ptr [dlg_state], 1
    # what is ticked to begin with
    mov r12, [r12+PLAN_DATA]
    mov rdi, [r12+VEC_LEN]
    inc rdi
    call alloc
    mov [dlg_ticks], rax
    mov rsi, [r12+VEC_AT]
    mov rcx, [r12+VEC_LEN]
1:  test rcx, rcx
    jz 8f
    cmp qword ptr [rsi+LEFT_SURE], 0
    setne [rax]
    inc rax
    add rsi, LEFT_BYTES
    dec rcx
    jmp 1b
8:  call damage_all
9:  done
fn plan_done
    mov rbx, rdi
    mov r12, rsi
    inv plan_part, rbx, r12         # (the news and the end may come as one)
    cmp [dlg_serial], r12
    jne 9f
    mov qword ptr [dlg_job], 0
    cmp qword ptr [dialog_open], 0
    je 9f
    cmp qword ptr [dlg_state], 0
    jne 9f
    mov qword ptr [dlg_state], 2
    ldstr rax, rdx, rbx+JOB_ERROR
    ststr dlg_error, rax, rdx
    call damage_all
9:  inv region_later, rbx
    done
# Nobody waits for the answer any more
fn dialog_drop
    inc qword ptr [dlg_serial]
    cmp qword ptr [dlg_job], 0
    je 1f
    inv task_kill, [dlg_job]
    mov qword ptr [dlg_job], 0
1:  done
fn dialog_close
    call dialog_drop
    mov qword ptr [dialog_open], 0
    movups xmm0, [focus_before]
    movups [focus], xmm0
    call damage_all
    done
fn dialog_confirm
    cmp qword ptr [dlg_state], 1
    jne 9f
    xor r15d, r15d
    cmp qword ptr [dlg_data], 0
    je 3f
    mov edi, 16
    call vec_new
    mov r15, rax
    mov rax, [dlg_plan]
    mov rax, [rax+PLAN_DATA]
    mov r12, [rax+VEC_AT]
    mov r13, [rax+VEC_LEN]
    mov r14, [dlg_ticks]
1:  test r13, r13
    jz 3f
    cmp byte ptr [r14], 0
    je 2f
    inv vec_push_str, r15, [r12+LEFT_PATH], [r12+LEFT_PATH+8]
2:  add r12, LEFT_BYTES
    inc r14
    dec r13
    jmp 1b
3:  call dialog_close
    mov qword ptr [focus], 0
    inv enqueue, W_DELETE, [dlg_app], [dlg_plan], r15
9:  done

# ---- notices ----
# rdi, rsi: title, rdx, rcx: text, r8: it is bad news, r9: something is in the Trash. Good news leaves by itself; bad news waits to be read.
fn notify_user, 4
    mov r12, rdx
    mov r13, rcx
    mov [rbp+v0], r8
    mov [rbp+v1], r9
    call dup
    mov r14, rax
    mov r15, rdx
    inv dup, r12, r13
    mov r12, rax
    mov r13, rdx
    cmp qword ptr [notice_count], NOTICES
    jb 1f
    mov rdi, [notices+N_ID]
    call notice_away
1:  mov rbx, [notice_count]
    shl ebx, 6
    add rbx, offset notices
    inc qword ptr [notice_count]
    inc qword ptr [notice_number]
    mov rax, [notice_number]
    mov [rbx+N_ID], rax
    ststr rbx+N_TITLE, r14, r15
    ststr rbx+N_TEXT, r12, r13
    mov rax, [rbp+v0]
    mov [rbx+N_FAILED], rax
    mov rcx, [rbp+v1]
    mov [rbx+N_TRASH], rcx
    mov qword ptr [rbx+N_UNTIL], 0
    test rax, rax
    jnz 2f
    call ticks
    add rax, 8000
    mov [rbx+N_UNTIL], rax
2:  call damage_all
    done
# rdi: which: it goes, and those after it move up
leaf notice_away
    mov ecx, offset notices
    mov eax, [notice_count]
    shl eax, 6
    add eax, offset notices
1:  cmp ecx, eax
    jae 9f
    cmp [rcx+N_ID], rdi
    je 2f
    add ecx, N_BYTES
    jmp 1b
2:  mov edi, ecx
    lea esi, [rcx+N_BYTES]
    mov ecx, eax
    sub ecx, esi
    rep movsb
    dec qword ptr [notice_count]
    jmp damage_all
9:  ret

# ---- the clock ----
# Does what is due → rax: in how many milliseconds something will be, or -1
fn timers
    call ticks
    mov r12, rax
    mov r13, 0x7fffffffffff
    cmp qword ptr [updates_at], 0
    je 1f
    cmp r12, [updates_at]
    jl 11f
    call updates_soon
    jmp 1f
11: mov r13, [updates_at]
1:  cmp qword ptr [settles], 0
    je 2f
    cmp r12, [settles]
    jl 12f
    mov qword ptr [settles], 0
    call damage_all
    jmp 2f
12: mov rax, [settles]
    cmp r13, rax
    cmovg r13, rax
2:  xor ebx, ebx
3:  cmp rbx, [notice_count]
    jae 5f
    mov eax, ebx
    shl eax, 6
    mov rcx, [notices+rax+N_UNTIL]
    test rcx, rcx
    jz 4f
    cmp r12, rcx
    jl 31f
    mov rdi, [notices+rax+N_ID]
    call notice_away
    jmp 3b
31: cmp r13, rcx
    cmovg r13, rcx
4:  inc ebx
    jmp 3b
5:  mov rax, r13
    sub rax, r12
    mov rcx, 1<<40
    cmp rax, rcx
    jl 9f
    mov rax, -1
9:  done
