# The keyboard. The display server says which key was pressed and hands out a description of what the keys mean, the keymap of XKB as text.
# Only the few lines about a key that is pressed are ever read.
.include "macros.inc"
.include "ui.inc"
.include "wl.inc"

.set K_SHIFT, 1
.set K_LOCK, 2
.set K_CTRL, 4
.set K_ALT, 8
.set LEVELS, 8

.section .bss
.balign 8
map_text: .skip 8                   # the keymap
map_len: .skip 8
map_codes: .skip 16                 # its parts: which number has which name
map_types: .skip 16                 # what the modifiers do
map_symbols: .skip 16               # what each key writes
mods: .skip 4                       # which modifiers are on
group: .skip 4                      # which layout is
rep_rate: .skip 4                   # a second
rep_delay: .skip 4                  # milliseconds
.globl repeat_at, mods, map_text, map_len
repeat_at: .skip 8                  # when the key that is held counts again, 0: none does
rep_key: .skip 8
again: .skip 8                      # it is not pressed anew, it is held
dead: .skip 4                       # an accent that waits for its letter
.balign 8
written: .skip 16                   # what a key writes, as UTF-8
key_name: .skip 16                  # `<AE01>`
key_syms: .skip 4*LEVELS*4          # what it means: four layouts
key_types: .skip 16*4               # the name of its type in each
key_levels: .skip 4*4               # how many meanings
key_groups: .skip 8
key_repeats: .skip 8
key_pad: .skip 8                    # it belongs to the block of numbers
type_mask: .skip 8                  # the modifiers the type looks at

# → eax: 1 shift, 4 control, 8 alt
leaf keys_held
    mov eax, [mods]
    and eax, K_SHIFT|K_CTRL|K_ALT
    ret
leaf keys_up
    mov qword ptr [repeat_at], 0
    mov dword ptr [mods], 0
    ret

fn keyboard_says
    mov rbx, rdx
    test esi, esi
    jz 1f
    cmp esi, 2
    je 2f
    cmp esi, 3
    je 3f
    cmp esi, 4
    je 4f
    cmp esi, 5
    jne 9f
    mov eax, [rbx]
    mov [rep_rate], eax
    mov eax, [rbx+4]
    mov [rep_delay], eax
    jmp 9f
1:  # the keymap
    call wl_take_fd
    mov r12d, eax
    cmp eax, -1
    je 9f
    cmp dword ptr [rbx], 1
    jne 11f
    mov r13d, [rbx+4]               # (the descriptor is not among the numbers)
    cmp qword ptr [map_text], 0
    je 12f
    inv unmap, [map_text], [map_len]
    mov qword ptr [map_text], 0
12: xor edi, edi
    mov esi, r13d
    mov edx, 1
    mov r10d, 2                     # a copy of our own
    mov r8d, r12d
    xor r9d, r9d
    sys 9
    test rax, rax
    js 11f
    mov [map_text], rax
    mov [map_len], r13
    call map_parts
11: mov edi, r12d
    call sys_close
    jmp 9f
2:  call keys_up
    jmp 9f
3:  # a key
    mov eax, [rbx]
    mov [input_serial], eax
    mov r12d, [rbx+8]
    cmp dword ptr [rbx+12], 0
    jne 31f
    cmp [rep_key], r12
    jne 9f
    mov qword ptr [repeat_at], 0
    jmp 9f
31: mov edi, r12d
    call key_down
    cmp qword ptr [key_repeats], 0
    je 9f
    cmp dword ptr [rep_rate], 0
    je 9f
    mov [rep_key], r12
    call ticks
    mov ecx, [rep_delay]
    add rax, rcx
    mov [repeat_at], rax
    jmp 9f
4:  # the modifiers
    mov eax, [rbx+4]
    or eax, [rbx+8]
    or eax, [rbx+12]
    mov [mods], eax
    mov eax, [rbx+16]
    mov [group], eax
9:  done
# The key that is held counts again
fn key_again
    call ticks
    mov r12, rax
    mov eax, 1000
    xor edx, edx
    div dword ptr [rep_rate]
    add rax, r12
    mov [repeat_at], rax
    mov edi, [rep_key]
    mov qword ptr [again], 1
    call key_down
    mov qword ptr [again], 0
    done

# ---- the keymap ----
# Finds its parts
fn map_parts
    lit rdx, rcx, "xkb_keycodes"
    mov edi, offset map_codes
    call 1f
    lit rdx, rcx, "xkb_types"
    mov edi, offset map_types
    call 1f
    lit rdx, rcx, "xkb_symbols"
    mov edi, offset map_symbols
    call 1f
    done
1:  mov rbx, rdi
    mov qword ptr [rbx+8], 0
    inv str_find, [map_text], [map_len]
    cmp rax, -1
    je 2f
    mov r12, [map_text]
    add r12, rax
    mov r13, [map_text]
    add r13, [map_len]
    mov [rbx], r12
    mov rsi, r13
    sub rsi, r12
    lit rdx, rcx, "\n};"
    inv str_find, r12
    cmp rax, -1
    je 2f
    mov [rbx+8], rax
2:  ret

# A key was pressed. edi: its number
fn key_down
    mov r12d, edi
    mov qword ptr [key_repeats], 0
    cmp qword ptr [map_text], 0
    je 9f
    lea edi, [r12+8]
    call key_find
    jno 9f
    mov edi, [group]
    call key_means
    mov ebx, eax
    # those that only change others do not count again
    cmp ebx, 0xffe1
    jb 1f
    cmp ebx, 0xffee
    jbe 9f
1:  cmp ebx, 0xfe01
    jb 2f
    cmp ebx, 0xfe0f
    jbe 9f
2:  cmp ebx, 0xfe11
    jb 3f
    cmp ebx, 0xfe13
    jbe 9f
3:  mov qword ptr [key_repeats], 1
    # shortcuts: on a layout with other letters, by the letter another layout or the usual keyboard has there
    mov eax, [mods]
    test eax, K_CTRL
    jz 5f
    cmp ebx, 0x7f
    jb 5f
    cmp ebx, 0xff00
    jb 31f
    cmp ebx, 0xffff
    jbe 5f
31: xor r13d, r13d
32: cmp r13, [key_groups]
    jae 33f
    mov edi, r13d
    call key_means
    inc r13d
    cmp eax, 0x7f
    jae 32b
    test eax, eax
    jz 32b
    mov ebx, eax
    jmp 5f
33: lea eax, [r12-16]
    cmp eax, 38
    jae 5f
    movzx ebx, byte ptr [usual+rax]
5:  # what it writes
    mov dword ptr [written], 0
    mov eax, [dead]
    test eax, eax
    jz 6f
    mov dword ptr [dead], 0
    mov edi, eax
    mov esi, ebx
    call accented
    mov ebx, eax
6:  cmp ebx, 0xfe50
    jb 7f
    cmp ebx, 0xfe6f
    ja 7f
    mov [dead], ebx
    jmp 9f
7:  xor r14d, r14d
    mov eax, ebx
    cmp eax, 0x100
    jb 71f
    test eax, 0x1000000
    jz 8f
    and eax, 0xffffff
71: cmp eax, 32
    jb 8f
    mov edi, offset written
    mov esi, eax
    call put_utf8
    mov r14, rax
8:  # of a key that is held, only what moves something or writes comes again: nobody confirms anything by leaning on Enter
    cmp qword ptr [again], 0
    je 85f
    cmp ebx, 0xff09
    je 85f
    cmp ebx, 0xfe20
    je 85f
    lea eax, [rbx-0xff51]
    cmp eax, 3
    jbe 85f
    cmp qword ptr [focus], offset do_field
    jne 9f
    cmp qword ptr [dialog_open], 0
    jne 9f
    cmp ebx, 0xff0d
    je 9f
    cmp ebx, 0xff8d
    je 9f
    cmp ebx, 0xff1b
    je 9f
    cmp ebx, 0xffc2
    je 9f
85: call keys_held
    mov esi, eax
    mov ecx, r14d
    mov edx, offset written
    mov edi, ebx
    call key_pressed
    done
9:  done
.section .rodata
usual: .ascii "qwertyuiop[]\0\0asdfghjkl;'`\0\\zxcvbnm,./"

# rdi: where to, esi: a letter → rax: bytes
leaf put_utf8
    mov eax, esi
    cmp esi, 0x80
    jae 1f
    mov [rdi], al
    mov eax, 1
    ret
1:  cmp esi, 0x800
    jae 2f
    shr eax, 6
    or al, 0xc0
    mov [rdi], al
    mov eax, 2
    jmp 4f
2:  cmp esi, 0x10000
    jae 3f
    shr eax, 12
    or al, 0xe0
    mov [rdi], al
    mov eax, 3
    jmp 4f
3:  shr eax, 18
    or al, 0xf0
    mov [rdi], al
    mov eax, 4
4:  mov ecx, eax
5:  dec ecx
    jz 6f
    mov edx, esi
    and edx, 0x3f
    or edx, 0x80
    mov [rdi+rcx], dl
    shr esi, 6
    jmp 5b
6:  ret

# Looks up what the keymap says about a key: fills key_… in. edi: its number there → yes if it is in there
fn key_find, 2
    mov r15d, edi
    mov qword ptr [key_groups], 0
    mov qword ptr [key_pad], 0
    # `<AE01> = 10;`: its name
    mov rbx, [map_codes]
    mov r12, [map_codes+8]
    add r12, rbx
1:  cmp rbx, r12
    jae 90f
    cmp byte ptr [rbx], '<'
    je 2f
    inc rbx
    jmp 1b
2:  mov r13, rbx
3:  inc rbx
    cmp rbx, r12
    jae 90f
    cmp byte ptr [rbx], '>'
    jne 3b
    inc rbx
    mov r14, rbx                    # behind the name
4:  mov al, [rbx]
    inc rbx
    cmp al, 32
    jbe 4b
    cmp al, '='
    jne 1b
    call spaces
    xor eax, eax
5:  movzx ecx, byte ptr [rbx]
    sub ecx, '0'
    cmp ecx, 9
    ja 6f
    imul eax, eax, 10
    add eax, ecx
    inc rbx
    jmp 5b
6:  cmp eax, r15d
    jne 1b
    sub r14, r13
    cmp r14, 16
    ja 90f
    mov edi, offset key_name
    mov rsi, r13
    mov rcx, r14
    rep movsb
    # `key <AE01> { … };`
    mov rbx, [map_symbols]
    mov r12, [map_symbols+8]
    add r12, rbx
7:  mov rsi, r12
    sub rsi, rbx
    jle 90f
    inv str_find, rbx, , "offset key_name", r14
    cmp rax, -1
    je 90f
    lea r13, [rbx+rax]
    lea rbx, [r13+r14]
    # (it may be named among those that are modifiers, too)
    cmp dword ptr [r13-4], 0x2079656b # `key `
    jne 7b
    call spaces
    cmp byte ptr [rbx], '{'
    jne 7b
    inc rbx
    call key_read
    yes
90: no
# rbx: moves on to what is no space
leaf spaces
1:  cmp byte ptr [rbx], 32
    ja 2f
    cmp byte ptr [rbx], 0
    je 2f
    inc rbx
    jmp 1b
2:  ret

# What stands between the braces. rbx: where it begins
fn key_read, 4
    mov edi, offset key_syms
    xor eax, eax
    mov ecx, 2*LEVELS+8+2
    rep stosq
1:  call spaces
    mov al, [rbx]
    cmp al, '}'
    je 9f
    cmp al, 0
    je 9f
    cmp al, ','
    je 19f
    cmp al, '['
    je 5f
    # `name[Group1]= …`
    mov r12, rbx
2:  mov al, [rbx]
    or al, 32
    cmp al, 'a'
    jb 3f
    cmp al, 'z'
    ja 3f
    inc rbx
    jmp 2b
3:  mov r13, rbx
    sub r13, r12
    jz 19f
    mov qword ptr [rbp+v0], -1      # which layout
    cmp byte ptr [rbx], '['
    jne 4f
31: inc rbx
    movzx eax, byte ptr [rbx]
    test eax, eax
    jz 9f
    cmp eax, ']'
    je 32f
    sub eax, '1'
    cmp eax, 3
    ja 31b
    mov [rbp+v0], rax
    jmp 31b
32: inc rbx
4:  call spaces
    cmp byte ptr [rbx], '='
    jne 1b
    inc rbx
    call spaces
    if_is r12, r13, "type", 41f
    if_is r12, r13, "symbols", 45f
    # something else: to the end of it
40: mov al, [rbx]
    test al, al
    jz 9f
    cmp al, '['
    je 401f
    cmp al, ','
    je 1b
    cmp al, '}'
    je 1b
    inc rbx
    jmp 40b
401: mov al, [rbx]
    test al, al
    jz 9f
    inc rbx
    cmp al, ']'
    jne 401b
    jmp 1b
41: # `type= "ALPHABETIC"`
    cmp byte ptr [rbx], '"'
    jne 40b
    inc rbx
    mov r12, rbx
42: mov al, [rbx]
    test al, al
    jz 9f
    inc rbx
    cmp al, '"'
    jne 42b
    lea r13, [rbx-1]
    sub r13, r12
    mov eax, [rbp+v0]
    cmp eax, -1
    jne 44f
    xor eax, eax                    # for all of them
43: mov ecx, eax
    shl ecx, 4
    mov [key_types+rcx], r12
    mov [key_types+rcx+8], r13
    inc eax
    cmp eax, 4
    jb 43b
    jmp 1b
44: shl eax, 4
    mov [key_types+rax], r12
    mov [key_types+rax+8], r13
    jmp 1b
45: cmp byte ptr [rbx], '['
    jne 40b
    mov eax, [rbp+v0]
    cmp eax, -1
    jne 51f
5:  mov eax, [key_groups]           # `[ … ]`: the next one
51: cmp eax, 3
    ja 401b
    mov r14d, eax
    inc eax
    cmp [key_groups], rax
    jae 52f
    mov [key_groups], rax
52: inc rbx
    xor r15d, r15d                  # level
6:  call spaces
    mov al, [rbx]
    test al, al
    jz 9f
    cmp al, ']'
    je 8f
    cmp al, ','
    jne 61f
    inc rbx
    jmp 6b
61: cmp al, '{'                     # several at once: the first of them
    jne 62f
    inc rbx
    call spaces
62: mov r12, rbx
63: mov al, [rbx]
    cmp al, 32
    jbe 64f
    cmp al, ','
    je 64f
    cmp al, ']'
    je 64f
    cmp al, '}'
    je 64f
    inc rbx
    jmp 63b
64: cmp word ptr [r12], 0x504b      # KP_…
    jne 641f
    cmp byte ptr [r12+2], '_'
    jne 641f
    mov qword ptr [key_pad], 1
641: mov rsi, rbx
    sub rsi, r12
    inv symbol, r12
    cmp r15d, LEVELS
    jae 65f
    mov ecx, r14d
    shl ecx, 3
    add ecx, r15d
    mov [key_syms+rcx*4], eax
    inc r15d
65: # behind those that come with it
    call spaces
    mov al, [rbx]
    cmp al, ','
    je 6b
    cmp al, ']'
    je 6b
    test al, al
    jz 9f
    inc rbx
    jmp 65b
8:  inc rbx
    mov [key_levels+r14*4], r15d
    jmp 1b
19: inc rbx
    jmp 1b
9:  done

# rdi, rsi: a name → eax: what it stands for, see keysyms.s; 0 if nobody knows
fn symbol
    mov r12, rdi
    mov r13, rsi
    test r13, r13
    jz 9f
    movzx eax, byte ptr [r12]
    cmp r13, 1
    je 8f
    cmp eax, 'U'
    jne 2f
    lea rdi, [r12+1]
    lea rsi, [r13-1]
    call 6f
    jc 2f
    cmp eax, 0x100
    jb 8f
    or eax, 0x1000000
    jmp 8f
2:  cmp word ptr [r12], 0x7830      # 0x…
    jne 3f
    lea rdi, [r12+2]
    lea rsi, [r13-2]
    call 6f
    jnc 8f
3:  mov ebx, offset keysyms
4:  movzx ecx, byte ptr [rbx]
    test ecx, ecx
    jz 9f
    lea rax, [rbx+rcx+5]            # the next one
    cmp ecx, r13d
    jne 5f
    lea rdi, [rbx+1]
    mov rsi, r12
    repe cmpsb
    jne 5f
    mov eax, [rax-4]
    jmp 8f
5:  mov rbx, rax
    jmp 4b
6:  # rdi, rsi: a number of base 16 → eax, carry if it is none
    xor eax, eax
    test rsi, rsi
    jz 63f
61: movzx ecx, byte ptr [rdi]
    inc rdi
    sub ecx, '0'
    cmp ecx, 9
    jbe 62f
    or ecx, 32
    sub ecx, 'a'-'0'
    cmp ecx, 5
    ja 63f
    add ecx, 10
62: shl eax, 4
    or eax, ecx
    dec rsi
    jnz 61b
    clc
    ret
63: stc
    ret
9:  xor eax, eax
8:  done

# edi: which layout → eax: what the key that was looked up means with the modifiers as they are
fn key_means, 2
    mov ebx, edi
    mov rax, [key_groups]
    test eax, eax
    jz 9f
    cmp ebx, eax
    jb 1f
    mov eax, ebx                    # it has not that many
    xor edx, edx
    div dword ptr [key_groups]
    mov ebx, edx
1:  mov eax, ebx
    shl eax, 4
    mov r12, [key_types+rax]
    mov r13, [key_types+rax+8]
    mov r14d, ebx
    shl r14d, 3
    lea r14, [key_syms+r14*4]
    test r13, r13
    jnz 2f
    mov edi, [key_levels+rbx*4]
    mov rsi, r14
    call usual_type
    mov r12, rax
    mov r13, rdx
2:  inv type_level, r12, r13
    cmp eax, LEVELS
    jae 9f
    cmp eax, [key_levels+rbx*4]
    jae 9f
    mov eax, [r14+rax*4]
    # a type that does not care about Caps Lock leaves it to us
    mov ecx, [mods]
    and ecx, K_LOCK
    jz 8f
    test [type_mask], ecx
    jnz 8f
    mov ebx, eax
    and ebx, 0x1000000
    jnz 3f
    cmp eax, 0x100
    jae 8f
3:  and eax, 0xffffff
    call char_upper
    cmp eax, 0x100
    jb 8f
    or eax, 0x1000000
8:  done
9:  xor eax, eax
    done

# Keys that name no type have one by what they write. edi: how many meanings, rsi: they → rax, rdx: its name
fn usual_type
    mov r12d, edi
    mov r13, rsi
    cmp r12d, 1
    ja 1f
    lit rax, rdx, "ONE_LEVEL"
    done
1:  cmp qword ptr [key_pad], 0
    je 11f
    lit rax, rdx, "KEYPAD"
    cmp r12d, 2
    jbe 9f
    lit rax, rdx, "FOUR_LEVEL_KEYPAD"
    done
11: mov edi, [r13]
    mov esi, [r13+4]
    call letters_of
    mov ebx, eax
    cmp r12d, 2
    ja 2f
    lit rax, rdx, "ALPHABETIC"
    test ebx, ebx
    jnz 9f
    lit rax, rdx, "TWO_LEVEL"
    done
2:  test ebx, ebx
    jz 3f
    mov edi, [r13+8]
    mov esi, [r13+12]
    call letters_of
    mov ecx, eax
    lit rax, rdx, "FOUR_LEVEL_ALPHABETIC"
    test ecx, ecx
    jnz 9f
    lit rax, rdx, "FOUR_LEVEL_SEMIALPHABETIC"
    done
3:  lit rax, rdx, "FOUR_LEVEL"
9:  done
# edi, esi: two meanings → eax: 1 if they are a small letter and its capital
leaf letters_of
    xor eax, eax
    cmp edi, esi
    je 9f
    push rdi
    mov eax, esi
    and eax, 0xffffff
    call char_lower
    pop rdi
    and edi, 0xffffff
    cmp eax, edi
    sete al
    movzx eax, al
9:  ret

# What the modifiers do to a key of this type. rdi, rsi: its name → eax: which meaning, from 0
fn type_level, 4
    mov [rbp+v0], rdi
    mov [rbp+v1], rsi
    mov qword ptr [type_mask], 0
    mov rbx, [map_types]
    mov r12, [map_types+8]
    add r12, rbx
1:  mov rsi, r12
    sub rsi, rbx
    jle 80f
    inv str_find, rbx, , [rbp+v0], [rbp+v1]
    cmp rax, -1
    je 80f
    lea r13, [rbx+rax]
    mov rbx, [rbp+v1]
    add rbx, r13
    cmp byte ptr [r13-1], '"'       # `type "NAME" {`
    jne 1b
    cmp byte ptr [rbx], '"'
    jne 1b
    cmp dword ptr [r13-5], 0x20657079 # `ype `
    jne 1b
    mov qword ptr [rbp+v2], 0       # those it looks at
2:  # its lines
    inc rbx
    call spaces
    cmp rbx, r12
    jae 80f
    mov al, [rbx]
    cmp al, '{'
    je 2b
    cmp al, '}'
    je 80f
    cmp dword ptr [rbx], 0x69646f6d # `modifiers= Shift+Lock;`
    je 4f
    cmp dword ptr [rbx], 0x5b70616d # `map[Shift]= 2;`
    je 5f
3:  mov al, [rbx]
    cmp al, ';'
    je 2b
    cmp al, '}'
    je 80f
    inc rbx
    cmp rbx, r12
    jb 3b
    jmp 80f
4:  add rbx, 9
    call spaces
    cmp byte ptr [rbx], '='
    jne 3b
    inc rbx
    call mask_of
    mov [rbp+v2], eax
    mov [type_mask], eax
    jmp 3b
5:  add rbx, 4
    call mask_of
    mov ecx, [mods]
    and ecx, [rbp+v2]
    cmp ecx, eax
    jne 3b
    # this one: `]= 2` or `]= Level2`
6:  movzx eax, byte ptr [rbx]
    cmp eax, ';'
    je 80f
    test eax, eax
    jz 80f
    inc rbx
    sub eax, '1'
    cmp eax, LEVELS-1
    ja 6b
    done
80: xor eax, eax
    done
# rbx: `Shift+LevelThree` → eax: their bits; rbx is behind them then
fn mask_of
    xor r14d, r14d
1:  call spaces
    mov r12, rbx
2:  movzx eax, byte ptr [rbx]
    mov ecx, eax
    or ecx, 32
    sub ecx, 'a'
    cmp ecx, 25
    jbe 3f
    sub eax, '0'
    cmp eax, 9
    ja 4f
3:  inc rbx
    jmp 2b
4:  mov r13, rbx
    sub r13, r12
    mov r15d, offset mod_names
5:  mov rdx, [r15]
    test rdx, rdx
    jz 6f
    inv str_eq, r12, r13, , [r15+8]
    jyes 51f
    add r15, 24
    jmp 5b
51: or r14d, [r15+16]
6:  call spaces
    cmp byte ptr [rbx], '+'
    jne 7f
    inc rbx
    jmp 1b
7:  mov eax, r14d
    # (rbx goes back to whoever called with where it is now)
    mov [rbp-8], rbx
    done
.section .rodata
.macro modifier name, bits
    .pushsection .rodata.text, "a", @progbits
771: .ascii "\name"
772: .byte 0
    .popsection
    .quad 771b, 772b-771b, \bits
.endm
.balign 8
mod_names:                          # the names keymaps give to the eight there are
    modifier "Shift", 1
    modifier "Lock", 2
    modifier "Control", 4
    modifier "Mod1", 8
    modifier "Mod2", 16
    modifier "Mod3", 32
    modifier "Mod4", 64
    modifier "Mod5", 128
    modifier "Alt", 8
    modifier "Meta", 8
    modifier "NumLock", 16
    modifier "LevelFive", 32
    modifier "Super", 64
    modifier "Hyper", 64
    modifier "LevelThree", 128
    modifier "AltGr", 128
    .quad 0

# ---- accents ----
# edi: a key for an accent, esi: the one after it → eax: both together, or the second alone
fn accented
    mov ebx, esi
    sub edi, 0xfe50
    cmp edi, 0xc
    ja 8f
    mov r12d, edi
    xor r13d, r13d                  # a capital?
    mov eax, ebx
    sub eax, 'A'
    cmp eax, 25
    ja 1f
    mov r13d, 1
    or ebx, 32
1:  mov rsi, [accents_at+r12*8]
    xor edx, edx
2:  movzx eax, word ptr [rsi]
    test eax, eax
    jz 7f
    cmp eax, ebx
    je 3f
    add rsi, 4
    jmp 2b
3:  movzx ebx, word ptr [rsi+2]
    test r13d, r13d
    jz 5f
    # the capital is 32 below in the first 256, and one below otherwise
    cmp ebx, 0x100
    jae 4f
    cmp ebx, 0xff                   # (but for this one)
    je 41f
    sub ebx, 32
    jmp 5f
41: mov ebx, 0x178
    jmp 5f
4:  dec ebx
5:  mov eax, ebx
    cmp eax, 0x100
    jb 9f
    or eax, 0x1000000
    done
7:  # nothing of that kind: the second alone
    test r13d, r13d
    jz 8f
    and ebx, -33
8:  mov eax, ebx
9:  done
.section .rodata
.balign 8
accents_at: .quad a_grave, a_acute, a_circumflex, a_tilde, a_macron, a_breve, a_dot, a_diaeresis, a_ring, a_double, a_caron, a_cedilla, a_ogonek
a_grave: .short 'a',0xe0, 'e',0xe8, 'i',0xec, 'o',0xf2, 'u',0xf9, 'n',0x1f9, 32,'`', 0
a_acute: .short 'a',0xe1, 'e',0xe9, 'i',0xed, 'o',0xf3, 'u',0xfa, 'y',0xfd, 'c',0x107, 'l',0x13a, 'n',0x144, 'r',0x155, 's',0x15b, 'z',0x17a, 32,0xb4, 0
a_circumflex: .short 'a',0xe2, 'e',0xea, 'i',0xee, 'o',0xf4, 'u',0xfb, 'c',0x109, 'g',0x11d, 'h',0x125, 'j',0x135, 's',0x15d, 'w',0x175, 'y',0x177, 32,'^', 0
a_tilde: .short 'a',0xe3, 'n',0xf1, 'o',0xf5, 'i',0x129, 'u',0x169, 32,'~', 0
a_macron: .short 'a',0x101, 'e',0x113, 'i',0x12b, 'o',0x14d, 'u',0x16b, 0
a_breve: .short 'a',0x103, 'e',0x115, 'g',0x11f, 'i',0x12d, 'o',0x14f, 'u',0x16d, 0
a_dot: .short 'c',0x10b, 'e',0x117, 'g',0x121, 'z',0x17c, 0
a_diaeresis: .short 'a',0xe4, 'e',0xeb, 'i',0xef, 'o',0xf6, 'u',0xfc, 'y',0xff, 32,0xa8, 0
a_ring: .short 'a',0xe5, 'u',0x16f, 0
a_double: .short 'o',0x151, 'u',0x171, 0
a_caron: .short 'c',0x10d, 'd',0x10f, 'e',0x11b, 'n',0x148, 'r',0x159, 's',0x161, 't',0x165, 'z',0x17e, 0
a_cedilla: .short 'c',0xe7, 's',0x15f, 't',0x163, 0
a_ogonek: .short 'a',0x105, 'e',0x119, 'i',0x12f, 'u',0x173, 0
