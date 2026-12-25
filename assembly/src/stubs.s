.include "macros.inc"
.include "ui.inc"
.section .bss
.balign 8
fr_at: .skip 8
fr_end: .skip 8
fr_heap: .skip 8
fr_base: .skip 8
leaf damage_all
    ret
leaf window_back
    ret
leaf do_minimize
    ret
leaf do_maximize
    ret
leaf clip_copy
    ret
leaf clip_paste
    ret
leaf look_changed
    ret
leaf show_tip
    ret
fn pointer_at
    mov [mouse_x], edi
    mov [mouse_y], esi
    call zone_at
    test rax, rax
    jz 9f
    mov rcx, [rax+Z_DO]
    mov [hot], rcx
    mov rcx, [rax+Z_ARG]
    mov [hot+8], rcx
9:  done
leaf scan_begin
    jmp rescan
fn frame_begin
    cmp qword ptr [fr_base], 0
    jne 1f
    mov edi, 0x4000000
    call map_private
    mov [fr_base], rax
    mov [fr_heap], rax
1:  mov rax, [heap_at]
    mov [fr_at], rax
    mov rax, [heap_end]
    mov [fr_end], rax
    mov rax, [fr_heap]
    mov [heap_at], rax
    mov rcx, [fr_base]
    add rcx, 0x4000000
    mov [heap_end], rcx
    mov rdi, [fr_base]
    call heap_release
    done
fn frame_end
    mov rax, [heap_at]
    mov [fr_heap], rax
    mov rax, [fr_at]
    mov [heap_at], rax
    mov rax, [fr_end]
    mov [heap_end], rax
    done
fn window_init
    inv checks_init, "offset checks"
    inv updates_load, "offset checks"
    call prefs_load
    call theme_read
    call palette
    call pictures_init
    inv fonts_load, [desk_font], [desk_font+8]
    done
