# Text: reads TrueType fonts, places letters (with the kerning of the font) and draws them. Every letter is drawn once for each size and
# place between two pixels, and kept.
.include "macros.inc"

.set FONT_AT, 0                     # the file in memory; 0: no such font
.set FONT_UPEM, 8
.set FONT_ASC, 12                   # units above the line, and below it
.set FONT_DESC, 16
.set FONT_XH, 20                    # height of x and of H
.set FONT_CAP, 24
.set FONT_LONG, 28                  # places are four bytes each, not two
.set FONT_HMTX, 32
.set FONT_WIDTHS, 40
.set FONT_GLYPHS, 44
.set FONT_LOCA, 48
.set FONT_GLYF, 56
.set FONT_CMAP, 64
.set FONT_CMAP_KIND, 72             # 4 or 12
.set FONT_KERNS, 80                 # list: which lookup, where the table is
.set FONT_KERN_KEPT, 112            # what was looked up before
.set FONT_LOW, 120                  # glyphs of the first letters
.set FONT_BYTES, 128
.set FONTS, 12                      # 0 regular, 1 medium, 2 semibold, then those for letters these do not have
.set LOW, 0x500
.set KERN_KEPT, 8192

.section .bss
.balign 16
.globl fonts, ts_size, ts_font, ts_color, ts_line
fonts: .skip FONTS*FONT_BYTES
opening: .skip FONT_BYTES
fallbacks: .skip 8                  # how many there are behind the three
ts_size: .skip 4                    # of the text that is written, in units (64 are a pixel)
ts_font: .skip 4
ts_color: .skip 4
ts_line: .skip 4                    # the height of its lines, in units
.set LETTERS, 4096
.globl sh_count, sh_width, sh_x, sh_at, sh_glyph, sh_goes
sh_count: .skip 8                   # the line that was shaped last
sh_width: .skip 8
.balign 16
sh_glyph: .skip LETTERS*4           # its glyphs, with the font in the upper half
sh_x: .skip LETTERS*4               # where each begins, in units, as floats
sh_at: .skip LETTERS*4              # which byte of the text it stands for
sh_goes: .skip LETTERS+8            # and which way it is written, see goes
.balign 16
points: .skip 12*8192               # an outline: x, y, on the curve or a control point
point_count: .skip 8
ends: .skip 4*1024                  # the last point of each part
end_count: .skip 8
.set KEPT, 16384
glyph_map: .skip 16*KEPT            # key, picture
glyph_heap: .skip 8
glyph_heap_at: .skip 8
glyph_heap_end: .skip 8
lut_color: .skip 4
.balign 16
lut: .skip 256                      # what is covered → how much of the colour, for this colour

.section .rodata
.balign 4
f64: .float 64
f_1_64: .float 0.015625
f_quarter: .float 0.25
f_half2: .float 0.5
f_four: .float 4
f_one2: .float 1
f_over: .float 0.024                # round letters reach so much further than flat ones
f_1_16384: .float 0.00006103515625

.macro be16 r, at                   # a number as fonts have them
    movzx \r, word ptr [\at]
    bswap \r
    shr \r, 16
.endm
.macro be16s r, at
    movzx \r, word ptr [\at]
    bswap \r
    sar \r, 16
.endm
.macro be32 r, at
    mov \r, [\at]
    bswap \r
.endm

# rdi: font file, esi: name of a table (four letters) → rax: the table, or 0
fn font_table
    be16 ecx, rdi+4
    lea rdx, [rdi+12]
1:  dec ecx
    js 9f
    cmp [rdx], esi
    je 2f
    add rdx, 16
    jmp 1b
2:  be32 eax, rdx+8
    add rax, rdi
    test rax, rax
    done
9:  no

# rdi, rsi: file, edx: which one in it, rcx: where to → yes if it is a font that can be used
fn font_open, 5
    mov [rbp+v4], rcx
    movzx r12d, dx                  # (the rest is a weight, for files with all of them)
    mov r8, rdi
    mov ebx, offset opening         # what is there stays until this one has turned out to be good
    mov rdi, rbx
    mov ecx, FONT_BYTES/8
    xor eax, eax
    rep stosq
    mov rdi, r8
    call map_file
    test rax, rax
    jz 9f
    mov r13, rax
    mov eax, [r13]
    cmp eax, 0x66637474             # a collection
    jne 1f
    be32 eax, r13+r12*4+12
    mov r14, r13
    add r14, rax
    # (the places in such a file count from its start: a copy of the directory with them moved is not needed, as they already do)
    mov eax, [r14]
    jmp 2f
1:  mov r14, r13
2:  cmp eax, 0x00000100
    je 3f
    cmp eax, 0x65757274
    jne 9f
3:  mov [rbp+v0], r14               # directory
    mov [rbp+v1], r13               # file
    mov esi, 0x64616568             # head
    call 8f
    be16 ecx, rax+18
    mov [rbx+FONT_UPEM], ecx
    be16 ecx, rax+50
    mov [rbx+FONT_LONG], ecx
    mov esi, 0x61656868             # hhea
    call 8f
    be16s ecx, rax+4
    mov [rbx+FONT_ASC], ecx
    be16s ecx, rax+6
    neg ecx
    mov [rbx+FONT_DESC], ecx
    be16 ecx, rax+34
    mov [rbx+FONT_WIDTHS], ecx
    mov esi, 0x78746d68             # hmtx
    call 8f
    mov [rbx+FONT_HMTX], rax
    mov esi, 0x7078616d             # maxp
    call 8f
    be16 ecx, rax+4
    mov [rbx+FONT_GLYPHS], ecx
    mov esi, 0x61636f6c             # loca
    call 8f
    mov [rbx+FONT_LOCA], rax
    mov esi, 0x66796c67             # glyf
    call 8f
    mov [rbx+FONT_GLYF], rax
    mov esi, 0x322f534f             # OS/2
    call 81f
    jz 4f
    be16 ecx, rax
    cmp ecx, 2
    jb 4f
    be16s ecx, rax+86
    mov [rbx+FONT_XH], ecx
    be16s ecx, rax+88
    mov [rbx+FONT_CAP], ecx
4:  # the table of letters: the full one if there is one
    mov esi, 0x70616d63             # cmap
    call 8f
    mov r14, rax
    be16 ecx, r14+2
    lea rdx, [r14+4]
41: dec ecx
    js 5f
    be32 eax, rdx+4
    add rax, r14
    mov esi, [rdx]
    add rdx, 8
    be16 edi, rax
    cmp edi, 12
    je 42f
    cmp edi, 4
    jne 41b
    cmp esi, 0x01000300             # (Windows, basic plane)
    je 43f
    and esi, 0xffff
    jnz 41b                         # (or any for Unicode)
43: cmp dword ptr [rbx+FONT_CMAP_KIND], 12
    je 41b
42: mov [rbx+FONT_CMAP], rax
    mov [rbx+FONT_CMAP_KIND], edi
    jmp 41b
5:  cmp qword ptr [rbx+FONT_CMAP], 0
    je 9f
    mov [rbx+FONT_AT], r13
    mov edi, LOW*2+KERN_KEPT*8
    call map_private
    mov [rbx+FONT_LOW], rax
    lea rcx, [rax+LOW*2]
    mov [rbx+FONT_KERN_KEPT], rcx
    lea rdi, [rbx+FONT_KERNS]
    inv vec_init, , 16
    mov esi, 0x534f5047             # GPOS
    call 81f
    jz 7f
    inv find_kerns, rbx, rax
7:  mov rsi, rbx
    mov rdi, [rbp+v4]
    mov ecx, FONT_BYTES/8
    rep movsq
    yes
8:  call 81f                        # a table there has to be
    jz 82f
    ret
82: add rsp, 8
9:  no
81: mov r15d, esi
    mov rdi, [rbp+v0]
    sub rsp, 8
    call font_table
    add rsp, 8
    jz 83f
    sub rax, [rbp+v0]
    add rax, [rbp+v1]
    test rax, rax
83: ret

# rdi, rsi: path → rax: the file in memory, or 0; rdx: its length
fn map_file, 19
    xor edx, edx
    call sys_open
    test eax, eax
    js 9f
    mov ebx, eax
    mov edi, eax
    lea rsi, [rbp+v18]
    sys 5
    mov r12, [rbp+v18+48]
    xor r13d, r13d
    test r12, r12
    jz 1f
    xor edi, edi
    mov rsi, r12
    mov edx, 1
    mov r10d, 2
    mov r8d, ebx
    xor r9d, r9d
    sys 9
    test rax, rax
    js 1f
    mov r13, rax
1:  mov edi, ebx
    call sys_close
    mov rax, r13
    mov rdx, r12
    test rax, rax
    done
9:  no

# rdi: font, rsi: its GPOS table: finds the tables with pairs of letters that stand closer or further apart
fn find_kerns, 4
    mov rbx, rdi
    mov r12, rsi
    be16 eax, r12+6
    lea r13, [r12+rax]              # features
    be16 ecx, r13
    lea rdx, [r13+2]
1:  dec ecx
    js 9f
    cmp dword ptr [rdx], 0x6e72656b # kern
    je 2f
    add rdx, 6
    jmp 1b
2:  be16 eax, rdx+4
    add r13, rax                    # the feature
    be16 eax, r12+8
    lea r14, [r12+rax]              # all lookups
    be16 ecx, r14
    mov [rbp+v0], rcx
    # in the order the lookups have, whatever that of the feature is
    xor r15d, r15d
3:  cmp r15, [rbp+v0]
    jae 9f
    be16 ecx, r13+2
    lea rdx, [r13+4]
31: dec ecx
    js 8f
    be16 eax, rdx
    add rdx, 2
    cmp eax, r15d
    jne 31b
    be16 eax, r14+r15*2+2
    lea r12, [r14+rax]              # one lookup
    be16 eax, r12
    mov [rbp+v1], rax               # its kind
    be16 eax, r12+4
    mov [rbp+v2], rax               # how many tables
    mov qword ptr [rbp+v3], 0
4:  mov rcx, [rbp+v3]
    cmp rcx, [rbp+v2]
    jae 8f
    be16 eax, r12+rcx*2+6
    add rax, r12
    inc qword ptr [rbp+v3]
    mov rdx, [rbp+v1]
    cmp edx, 9                      # it says where the real one is
    jne 5f
    be16 edx, rax+2
    be32 ecx, rax+4
    add rax, rcx
5:  cmp edx, 2
    jne 4b
    push rax
    push rax
    lea rdi, [rbx+FONT_KERNS]
    call vec_push
    pop rcx
    pop rcx
    mov [rax], r15
    mov [rax+8], rcx
    jmp 4b
8:  inc r15
    jmp 3b
9:  done

# rdi: a table of glyphs, esi: a glyph → eax: which one it is in there, or -1. Changes rcx, rdx, r8 and r9.
leaf coverage
    be16 eax, rdi
    be16 edx, rdi+2                 # how many
    xor ecx, ecx
    cmp eax, 1
    jne 3f
1:  cmp ecx, edx
    jae 9f
    lea eax, [rcx+rdx]
    shr eax, 1
    be16 r8d, rdi+rax*2+4
    cmp r8d, esi
    je 2f
    ja 11f
    lea ecx, [rax+1]
    jmp 1b
11: mov edx, eax
    jmp 1b
2:  ret
3:  cmp ecx, edx
    jae 9f
    lea eax, [rcx+rdx]
    shr eax, 1
    lea r9d, [rax+rax*2]
    lea r9, [rdi+r9*2+4]
    be16 r8d, r9
    cmp esi, r8d
    jb 31f
    be16 r8d, r9+2
    cmp esi, r8d
    ja 32f
    be16 eax, r9+4
    be16 r8d, r9
    sub eax, r8d
    add eax, esi
    ret
31: mov edx, eax
    jmp 3b
32: lea ecx, [rax+1]
    jmp 3b
9:  mov eax, -1
    ret
# rdi: a table of classes, esi: a glyph → eax: its class
leaf glyph_class
    be16 eax, rdi
    cmp eax, 1
    jne 2f
    be16 eax, rdi+2
    be16 edx, rdi+4
    sub esi, eax
    jb 9f
    cmp esi, edx
    jae 9f
    be16 eax, rdi+rsi*2+6
    ret
2:  be16 edx, rdi+2
    xor ecx, ecx
3:  cmp ecx, edx
    jae 9f
    lea eax, [rcx+rdx]
    shr eax, 1
    lea r9d, [rax+rax*2]
    lea r9, [rdi+r9*2+4]
    be16 r8d, r9
    cmp esi, r8d
    jb 31f
    be16 r8d, r9+2
    cmp esi, r8d
    ja 32f
    be16 eax, r9+4
    ret
31: mov edx, eax
    jmp 3b
32: lea ecx, [rax+1]
    jmp 3b
9:  xor eax, eax
    ret

# rdi: font, esi, edx: two glyphs → eax: how much further apart they stand, in units of the font
fn kern, 6
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    cmp qword ptr [rbx+FONT_KERNS+VEC_LEN], 0
    je 9f
    mov eax, r12d
    shl rax, 16
    or rax, r13
    inc rax
    mov rcx, rax
    imul rcx, rcx, 0x5E3779B1
    shr rcx, 16
    and ecx, KERN_KEPT-1
    shl ecx, 3
    add rcx, [rbx+FONT_KERN_KEPT]
    mov [rbp+v0], rcx
    mov [rbp+v1], rax
    mov rdx, [rcx]
    mov rsi, rdx
    shl rsi, 16
    shr rsi, 16
    cmp rsi, rax
    jne 1f
    sar rdx, 48
    mov eax, edx
    done
1:  xor r15d, r15d                  # the sum
    mov qword ptr [rbp+v2], -1      # the lookup that has said something
    mov r14, [rbx+FONT_KERNS+VEC_AT]
    mov rax, [rbx+FONT_KERNS+VEC_LEN]
    mov [rbp+v3], rax
2:  dec qword ptr [rbp+v3]
    js 8f
    mov rax, [r14]
    cmp rax, [rbp+v2]
    je 7f
    mov rbx, [r14+8]
    be16 eax, rbx+2
    lea rdi, [rbx+rax]
    mov esi, r12d
    call coverage
    test eax, eax
    js 7f
    mov r10d, eax
    # how large the two records are, and where the step is in the first
    be16 r8d, rbx+4
    be16 r9d, rbx+6
    popcnt r11d, r8d
    popcnt r9d, r9d
    add r11d, r9d
    add r11d, r11d                  # bytes of both
    mov ecx, r8d
    and ecx, 3
    popcnt ecx, ecx
    add ecx, ecx                    # where it is
    and r8d, 4                      # whether there is one
    be16 eax, rbx
    cmp eax, 1
    jne 5f
    # pairs, by their second glyph
    be16 eax, rbx+r10*2+10
    lea rdi, [rbx+rax]
    be16 edx, rdi                   # how many
    add rdi, 2
    lea esi, [r11+2]                # bytes of one
    xor r9d, r9d
3:  cmp r9d, edx
    jae 7f
    lea eax, [r9+rdx]
    shr eax, 1
    mov r10d, eax
    imul r10d, esi
    be16 r11d, rdi+r10
    cmp r11d, r13d
    je 4f
    ja 31f
    lea r9d, [rax+1]
    jmp 3b
31: mov edx, eax
    jmp 3b
4:  lea rdi, [rdi+r10+2]
    jmp 6f
5:  # by the classes of both
    mov [rbp+v4], rcx
    mov [rbp+v4+4], r8d
    mov [rbp+v5], r11
    be16 eax, rbx+8
    lea rdi, [rbx+rax]
    mov esi, r12d
    call glyph_class
    mov r10d, eax
    be16 eax, rbx+10
    lea rdi, [rbx+rax]
    mov esi, r13d
    call glyph_class
    be16 ecx, rbx+14
    imul r10d, ecx
    add eax, r10d
    imul eax, [rbp+v5]
    lea rdi, [rbx+rax+16]
    mov ecx, [rbp+v4]
    mov r8d, [rbp+v4+4]
6:  mov rax, [r14]
    mov [rbp+v2], rax
    test r8d, r8d
    jz 7f
    be16s eax, rdi+rcx
    add r15d, eax
7:  add r14, 16
    jmp 2b
8:  mov rcx, [rbp+v0]
    mov rax, [rbp+v1]
    movsxd rdx, r15d
    shl rdx, 48
    or rax, rdx
    mov [rcx], rax
    mov eax, r15d
    done
9:  xor eax, eax
    done

# rdi: font, esi: a character → eax: its glyph, 0 when the font has none
leaf glyph_of
    cmp esi, LOW
    jae 1f
    mov rdx, [rdi+FONT_LOW]
    movzx eax, word ptr [rdx+rsi*2]
    test eax, eax
    jnz 9f
1:  push rsi
    push rdi
    call glyph_search
    pop rdi
    pop rsi
    cmp esi, LOW
    jae 9f
    mov rdx, [rdi+FONT_LOW]
    mov [rdx+rsi*2], ax
9:  ret
leaf glyph_search
    mov r8, [rdi+FONT_CMAP]
    cmp dword ptr [rdi+FONT_CMAP_KIND], 12
    jne 5f
    be32 edx, r8+12
    xor ecx, ecx
1:  cmp ecx, edx
    jae 9f
    lea eax, [rcx+rdx]
    shr eax, 1
    lea r9d, [rax+rax*2]
    lea r9, [r8+r9*4+16]
    be32 r10d, r9
    cmp esi, r10d
    jb 2f
    be32 r11d, r9+4
    cmp esi, r11d
    ja 3f
    be32 eax, r9+8
    sub eax, r10d
    add eax, esi
    ret
2:  mov edx, eax
    jmp 1b
3:  lea ecx, [rax+1]
    jmp 1b
9:  xor eax, eax
    ret
5:  # ends, starts, steps and places of the stretches
    cmp esi, 0xffff
    ja 9b
    be16 edx, r8+6                  # twice how many
    lea r9, [r8+14]
    xor ecx, ecx
6:  cmp ecx, edx
    jae 9b
    be16 eax, r9+rcx
    cmp esi, eax
    jbe 7f
    add ecx, 2
    jmp 6b
7:  lea r9, [r9+rdx+2]
    be16 r10d, r9+rcx
    cmp esi, r10d
    jb 9b
    lea r9, [r9+rdx]
    be16 r11d, r9+rcx               # step
    lea r9, [r9+rdx]
    be16 eax, r9+rcx
    test eax, eax
    jnz 8f
    lea eax, [rsi+r11]
    movzx eax, ax
    ret
8:  add r9, rcx
    add r9, rax
    sub esi, r10d
    be16 eax, r9+rsi*2
    test eax, eax
    jz 9b
    add eax, r11d
    movzx eax, ax
    ret

# rdi: font, esi: glyph → eax: how wide it is, in units of the font
leaf glyph_width
    mov eax, [rdi+FONT_WIDTHS]
    dec eax
    cmp esi, eax
    cmova esi, eax
    mov rdx, [rdi+FONT_HMTX]
    be16 eax, rdx+rsi*4
    ret

# Places the letters of a line. rdi, rsi: text, in the size and font that are set → sh_…
fn shape, 7
    mov r12, rdi
    lea r13, [rdi+rsi]
    mov [rbp+v0], rdi
    xor r14d, r14d                  # letters
    xorps xmm0, xmm0
    movss [rbp+v1], xmm0            # where the pen is
    mov eax, [ts_font]
    mov [rbp+v3], eax
    mov dword ptr [rbp+v2], -1      # the one before
    mov dword ptr [rbp+v5], 0       # whether it reaches over to the next (Arabic)
1:  cmp r12, r13
    jae 8f
    cmp r14d, LETTERS
    jae 8f
    movzx eax, byte ptr [r12]
    mov edx, 1
    cmp eax, 0x80
    jb 2f
    mov rdi, r12
    call utf8_get
    # what is not seen
    cmp eax, 0xad
    je 11f
    cmp eax, 0xfe0f
    je 11f
    cmp eax, 0xfeff
    je 11f
    mov ecx, eax
    sub ecx, 0x200b
    cmp ecx, 4
    ja 2f
11: add r12, rdx
    jmp 1b
2:  mov [rbp+v4], rdx
    mov [rbp+v6], eax               # what it is in the text
    mov [rbp+v6+4], edx
    mov ebx, eax
    mov ecx, 32                     # (a tab or the end of a line inside of one)
    cmp ebx, 32
    cmovb ebx, ecx
    inv goes, rbx
    mov [sh_goes+r14], al
    xor ecx, ecx
    lea eax, [rbx-0x600]
    cmp eax, 0x100
    jae 22f
    inv arabic, rbx, [rbp+v5], [rbp+v4]
    mov ebx, eax
    mov [rbp+v4], rdx
22: mov [rbp+v5], ecx
23: mov eax, [ts_font]
    mov [rbp+v3], eax
    imul edi, eax, FONT_BYTES
    add edi, offset fonts
    mov esi, ebx
    call glyph_of
    test eax, eax
    jnz 3f
    mov edi, ebx
    call fallback_for
    test eax, eax
    js 24f
    mov [rbp+v3], eax
    mov eax, edx
    jmp 3f
24: # (without its look between others, then)
    mov eax, [rbp+v6]
    cmp eax, 0x600
    jb 21f
    cmp eax, ebx
    je 21f
    mov ebx, eax
    mov eax, [rbp+v6+4]
    mov [rbp+v4], rax
    jmp 23b
21: xor eax, eax                    # (a box, until there is a font that has it)
3:  mov ebx, eax
    mov eax, [rbp+v3]
    shl eax, 16
    or ebx, eax
    # closer to the one before, or further away
    mov ecx, [rbp+v2]
    cmp ecx, -1
    je 4f
    mov eax, ecx
    xor eax, ebx
    shr eax, 16
    jnz 4f
    imul edi, dword ptr [rbp+v3], FONT_BYTES
    add edi, offset fonts
    movzx esi, cx
    movzx edx, bx
    call kern
    test eax, eax
    jz 4f
    call 7f
4:  mov [sh_glyph+r14*4], ebx
    mov eax, [rbp+v1]
    mov [sh_x+r14*4], eax
    mov rax, r12
    sub rax, [rbp+v0]
    mov [sh_at+r14*4], eax
    inc r14d
    mov [rbp+v2], ebx
    imul edi, dword ptr [rbp+v3], FONT_BYTES
    add edi, offset fonts
    movzx esi, bx
    call glyph_width
    call 7f
    add r12, [rbp+v4]
    jmp 1b
7:  # the pen moves by eax units of the font
    cvtsi2ss xmm0, eax
    cvtsi2ss xmm1, dword ptr [ts_size]
    mulss xmm0, xmm1
    imul ecx, dword ptr [rbp+v3], FONT_BYTES
    cvtsi2ss xmm1, dword ptr [fonts+rcx+FONT_UPEM]
    divss xmm0, xmm1
    addss xmm0, [rbp+v1]
    movss [rbp+v1], xmm0
    ret
8:  mov [sh_count], r14
    mov eax, [rbp+v1]
    mov [sh_width], eax
    mov [sh_x+r14*4], eax
    mov rax, r12
    sub rax, [rbp+v0]
    mov [sh_at+r14*4], eax
    done

# rdi, rsi: text → eax: how wide it is, in units, rounded up
leaf text_width
    push rbx
    call shape
    pop rbx
    movss xmm0, [sh_width]
    cvtss2si eax, xmm0
    cvtsi2ss xmm1, eax
    ucomiss xmm1, xmm0
    jae 1f
    inc eax
1:  ret

# ---- letters of other fonts ----
.section .bss
.balign 8
.set MISSING, 64
missing: .skip 4*MISSING            # letters no font has, or for which the right one was not asked for yet
missing_count: .skip 8
.globl fonts_wanted, missing, missing_count, fallbacks
fonts_wanted: .skip 8               # not 0: a letter came up that no font here has
# edi: a character → eax: which font has it, edx: its glyph there; eax below 0: none
fn fallback_for
    mov r12d, edi
    xor ebx, ebx
1:  cmp rbx, [fallbacks]
    jae 2f
    lea eax, [rbx+3]
    imul edi, eax, FONT_BYTES
    add edi, offset fonts
    mov esi, r12d
    call glyph_of
    inc ebx
    test eax, eax
    jz 1b
    mov edx, eax
    lea eax, [rbx+2]
    done
2:  # remembered, so that somebody can look for a font that has it
    mov rcx, [missing_count]
    xor eax, eax
3:  cmp rax, rcx
    jae 4f
    cmp [missing+rax*4], r12d
    je 9f
    inc eax
    jmp 3b
4:  cmp ecx, MISSING
    jae 9f
    mov [missing+rcx*4], r12d
    inc qword ptr [missing_count]
    mov qword ptr [fonts_wanted], 1
9:  mov eax, -1
    test eax, eax
    done

# ---- outlines ----
# rdi: font, esi: glyph, edx: how deep in one that is made of others → adds its outline to `points`, in units of the font
fn outline, 14
    .set o_font, v0
    .set o_depth, v1
    .set o_first, v2                # the first point that belongs to it
    .set o_flags, v3
    .set o_m, v5                    # four floats
    .set o_dx, v6
    .set o_dy, v6+4
    mov rbx, rdi
    mov [rbp+o_font], rdi
    mov [rbp+o_depth], rdx
    cmp edx, 6
    ja 99f
    cmp esi, [rbx+FONT_GLYPHS]
    jae 99f
    mov rdx, [rbx+FONT_LOCA]
    mov r12, [rbx+FONT_GLYF]
    cmp dword ptr [rbx+FONT_LONG], 0
    je 1f
    be32 eax, rdx+rsi*4
    be32 ecx, rdx+rsi*4+4
    jmp 2f
1:  be16 eax, rdx+rsi*2
    be16 ecx, rdx+rsi*2+2
    add eax, eax
    add ecx, ecx
2:  cmp eax, ecx
    jae 99f                         # nothing to see
    add r12, rax
    be16s r13d, r12                 # parts, below 0 when it is made of others
    add r12, 10
    test r13d, r13d
    js 10f
    # the last point of each part
    mov rax, [point_count]
    mov [rbp+o_first], rax
    mov rdi, [end_count]
    xor ecx, ecx
    mov r14d, 0                     # points
3:  cmp ecx, r13d
    jae 31f
    be16 eax, r12
    add r12, 2
    lea r14d, [rax+1]
    add eax, [rbp+o_first]
    cmp edi, 1024
    jae 99f
    mov [ends+rdi*4], eax
    inc edi
    inc ecx
    jmp 3b
31: mov [end_count], rdi
    mov rax, [rbp+o_first]
    add rax, r14
    cmp rax, 8192
    ja 99f
    mov [point_count], rax
    be16 eax, r12                   # (the instructions of its designer)
    lea r12, [r12+rax+2]
    # what each point is
    mov rax, [rbp+o_first]
    lea rbx, [rax+rax*2]
    lea rbx, [points+rbx*4]
    mov r15, rbx
    mov ecx, r14d
4:  test ecx, ecx
    jz 5f
    movzx eax, byte ptr [r12]
    inc r12
    mov [rbx+8], eax
    add rbx, 12
    dec ecx
    test al, 8
    jz 4b
    movzx edx, byte ptr [r12]
    inc r12
41: test edx, edx
    jz 4b
    test ecx, ecx
    jz 5f
    mov [rbx+8], eax
    add rbx, 12
    dec ecx
    dec edx
    jmp 41b
5:  # how far each is from the one before: first across, then up
    mov rbx, r15
    mov ecx, r14d
    xor edx, edx
51: test ecx, ecx
    jz 6f
    mov eax, [rbx+8]
    test al, 2
    jz 53f
    movzx esi, byte ptr [r12]
    inc r12
    test al, 16
    jnz 52f
    neg esi
52: add edx, esi
    jmp 54f
53: test al, 16
    jnz 54f
    be16s esi, r12
    add r12, 2
    add edx, esi
54: cvtsi2ss xmm0, edx
    movss [rbx], xmm0
    add rbx, 12
    dec ecx
    jmp 51b
6:  mov rbx, r15
    mov ecx, r14d
    xor edx, edx
61: test ecx, ecx
    jz 99f
    mov eax, [rbx+8]
    test al, 4
    jz 63f
    movzx esi, byte ptr [r12]
    inc r12
    test al, 32
    jnz 62f
    neg esi
62: add edx, esi
    jmp 64f
63: test al, 32
    jnz 64f
    be16s esi, r12
    add r12, 2
    add edx, esi
64: cvtsi2ss xmm0, edx
    movss [rbx+4], xmm0
    and dword ptr [rbx+8], 1
    add rbx, 12
    dec ecx
    jmp 61b
10: # made of others, each moved and perhaps made smaller
    be16 r13d, r12
    be16 r14d, r12+2
    add r12, 4
    test r13d, 1
    jz 11f
    be16s eax, r12
    be16s ecx, r12+2
    add r12, 4
    jmp 12f
11: movsx eax, byte ptr [r12]
    movsx ecx, byte ptr [r12+1]
    add r12, 2
12: test r13d, 2
    jnz 13f
    xor eax, eax                    # (by matching points: rare)
    xor ecx, ecx
13: cvtsi2ss xmm0, eax
    movss [rbp+o_dx], xmm0
    cvtsi2ss xmm0, ecx
    movss [rbp+o_dy], xmm0
    movss xmm5, [f_one2]
    xorps xmm6, xmm6
    movss [rbp+o_m], xmm5
    movss [rbp+o_m+4], xmm6
    movss [rbp+o_m+8], xmm6
    movss [rbp+o_m+12], xmm5
    test r13d, 8
    jz 14f
    mov edi, 0
    call 20f
    mov [rbp+o_m], eax
    mov [rbp+o_m+12], eax
    jmp 16f
14: test r13d, 0x40
    jz 15f
    call 20f
    mov [rbp+o_m], eax
    call 20f
    mov [rbp+o_m+12], eax
    jmp 16f
15: test r13d, 0x80
    jz 16f
    call 20f
    mov [rbp+o_m], eax
    call 20f
    mov [rbp+o_m+4], eax
    call 20f
    mov [rbp+o_m+8], eax
    call 20f
    mov [rbp+o_m+12], eax
16: mov rax, [point_count]
    mov [rbp+o_first], rax
    mov rdi, [rbp+o_font]
    mov esi, r14d
    mov rdx, [rbp+o_depth]
    inc edx
    call outline
    mov rax, [rbp+o_first]
    lea rbx, [rax+rax*2]
    lea rbx, [points+rbx*4]
    mov rcx, [point_count]
    sub rcx, rax
17: test ecx, ecx
    jz 18f
    movss xmm0, [rbx]
    movss xmm1, [rbx+4]
    movss xmm2, xmm0
    movss xmm3, xmm1
    mulss xmm0, [rbp+o_m]
    mulss xmm3, [rbp+o_m+8]
    addss xmm0, xmm3
    addss xmm0, [rbp+o_dx]
    mulss xmm2, [rbp+o_m+4]
    mulss xmm1, [rbp+o_m+12]
    addss xmm1, xmm2
    addss xmm1, [rbp+o_dy]
    movss [rbx], xmm0
    movss [rbx+4], xmm1
    add rbx, 12
    dec ecx
    jmp 17b
18: test r13d, 0x20
    jnz 10b
99: done
20: # → eax: a number between -2 and 2, as a float
    be16s eax, r12
    add r12, 2
    cvtsi2ss xmm0, eax
    mulss xmm0, [f_1_16384]
    movd eax, xmm0
    ret

# ---- pictures of letters ----
.set GL_LEFT, 0                     # where it begins, from the pen, in pixels
.set GL_TOP, 4                      # and above the line
.set GL_WIDE, 8
.set GL_HIGH, 12
.set GL_BITS, 16
.globl letters_forget
leaf letters_forget
    cmp qword ptr [glyph_heap], 0
    jne 1f
    mov edi, 0x8000000
    sub rsp, 8
    call map_private
    add rsp, 8
    mov [glyph_heap], rax
    lea rcx, [rax+0x7f00000]
    mov [glyph_heap_end], rcx
1:  mov rax, [glyph_heap]
    mov [glyph_heap_at], rax
    mov edi, offset glyph_map
    mov ecx, 2*KEPT
    xor eax, eax
    rep stosq
    ret

# edi: a glyph with its font, esi: its size in 64ths of a pixel, edx: quarters of a pixel it is moved to the right → rax: its picture, or
# 0 when there is nothing to see
fn letter, 8
    mov r12d, edi
    mov r13d, esi
    mov r14d, edx
    mov eax, esi
    shl rax, 2
    or rax, rdx
    shl rax, 32
    or rax, r12
    bts rax, 63                     # (never 0)
    mov [rbp+v0], rax
    mov rcx, rax
    mov rdx, 0x9E3779B97F4A7C15
    imul rcx, rdx
    shr rcx, 50
1:  and ecx, KEPT-1
    mov ebx, ecx
    shl ebx, 4
    add ebx, offset glyph_map
    cmp qword ptr [rbx], 0
    je 2f
    cmp [rbx], rax
    je 11f
    inc ecx
    jmp 1b
11: mov rax, [rbx+8]
    test rax, rax
    done
2:  # (full: begins anew)
    mov rax, [glyph_heap_at]
    cmp rax, [glyph_heap_end]
    jb 21f
    call letters_forget
21: inc qword ptr [glyph_heap_used]
    cmp qword ptr [glyph_heap_used], KEPT*3/4
    jb 22f
    mov qword ptr [glyph_heap_used], 0
    call letters_forget
22: mov rax, [rbp+v0]
    mov [rbx], rax
    mov qword ptr [point_count], 0
    mov qword ptr [end_count], 0
    mov eax, r12d
    shr eax, 16
    imul r15d, eax, FONT_BYTES
    add r15d, offset fonts
    movzx esi, r12w
    inv outline, r15, , 0
    cmp qword ptr [point_count], 0
    je 9f
    # pixels: right by the quarters, and up is down
    cvtsi2ss xmm8, r13d
    mulss xmm8, [f_1_64]            # pixels of its size
    cvtsi2ss xmm0, dword ptr [r15+FONT_UPEM]
    movss xmm9, xmm8
    divss xmm9, xmm0                # pixels of a unit
    movss [rbp+v1], xmm9
    mov rdi, r15
    movss xmm0, xmm8
    movss xmm1, xmm9
    call find_zones
    cvtsi2ss xmm10, r14d
    mulss xmm10, [f_quarter]
    movss xmm4, [f_big]             # its box
    movss xmm5, xmm4
    xorps xmm6, xmm6
    subss xmm6, xmm4
    movss xmm7, xmm6
    mov edi, offset points
    mov rcx, [point_count]
3:  movss xmm0, [rdi]
    mulss xmm0, [rbp+v1]
    addss xmm0, xmm10
    movss [rdi], xmm0
    minss xmm4, xmm0
    maxss xmm6, xmm0
    movss xmm0, [rdi+4]
    mulss xmm0, [rbp+v1]
    call to_zone
    xorps xmm1, xmm1
    subss xmm1, xmm0
    movss [rdi+4], xmm1
    minss xmm5, xmm1
    maxss xmm7, xmm1
    add rdi, 12
    dec ecx
    jnz 3b
    # whole pixels around it
    movss xmm0, xmm4
    call floor_int
    mov [rbp+v2], eax
    movss xmm0, xmm5
    call floor_int
    mov [rbp+v2+4], eax
    movss xmm0, xmm6
    call floor_int
    sub eax, [rbp+v2]
    lea eax, [rax+2]
    mov [rbp+v3], eax
    movss xmm0, xmm7
    call floor_int
    sub eax, [rbp+v2+4]
    lea eax, [rax+2]
    mov [rbp+v3+4], eax
    cmp eax, 1024
    ja 9f
    cmp dword ptr [rbp+v3], 1024
    ja 9f
    # its place in memory
    imul eax, [rbp+v3]
    add eax, GL_BITS+15
    and eax, -8
    mov r12, [glyph_heap_at]
    add [glyph_heap_at], rax
    mov eax, [rbp+v2]
    mov [r12+GL_LEFT], eax
    mov eax, [rbp+v2+4]
    mov [r12+GL_TOP], eax
    mov eax, [rbp+v3]
    mov [r12+GL_WIDE], eax
    mov eax, [rbp+v3+4]
    mov [r12+GL_HIGH], eax
    mov [rbx+8], r12
    call path_begin
    cvtsi2ss xmm0, dword ptr [rbp+v2]
    cvtsi2ss xmm1, dword ptr [rbp+v2+4]
    call trace
    lea rdi, [r12+GL_BITS]
    mov esi, [r12+GL_WIDE]
    mov edx, [r12+GL_HIGH]
    xor ecx, ecx
    call fill_mask
    mov rax, r12
    test rax, rax
    done
9:  mov qword ptr [rbx+8], 0
    no
.section .bss
.balign 8
glyph_heap_used: .skip 8
.section .rodata
.balign 4
f_big: .float 1e9

# xmm0 → eax: the next whole number below
leaf floor_int
    cvttss2si eax, xmm0
    cvtsi2ss xmm1, eax
    ucomiss xmm1, xmm0
    jbe 1f
    dec eax
1:  ret

# The outline in `points` as straight pieces. xmm0, xmm1: what is taken off.
fn trace, 8
    movss [rbp+v0], xmm0
    movss [rbp+v0+4], xmm1
    mov edi, offset points
    mov rcx, [point_count]
1:  movss xmm2, [rdi]
    subss xmm2, xmm0
    movss [rdi], xmm2
    movss xmm2, [rdi+4]
    subss xmm2, xmm1
    movss [rdi+4], xmm2
    add rdi, 12
    dec ecx
    jnz 1b
    xor r12d, r12d                  # part
    xor r13d, r13d                  # its first point
2:  cmp r12, [end_count]
    jae 9f
    mov r14d, [ends+r12*4]          # its last
    inc r12
    mov eax, r14d
    sub eax, r13d
    cmp eax, 1
    jl 8f
    # it begins at a point on the line: the first, or the last, or between two controls
    lea eax, [r13+r13*2]
    lea rbx, [points+rax*4]
    lea eax, [r14+r14*2]
    lea r15, [points+rax*4]
    mov eax, r13d
    cmp dword ptr [rbx+8], 0
    je 3f
    movss xmm0, [rbx]
    movss xmm1, [rbx+4]
    add rbx, 12
    jmp 5f
3:  movss xmm0, [r15]
    movss xmm1, [r15+4]
    cmp dword ptr [r15+8], 0
    je 4f
    sub r15, 12
    jmp 5f
4:  addss xmm0, [rbx]
    mulss xmm0, [f_half2]
    addss xmm1, [rbx+4]
    mulss xmm1, [f_half2]
5:  movss [rbp+v1], xmm0
    movss [rbp+v1+4], xmm1
    call path_move
6:  cmp rbx, r15
    ja 7f
    movss xmm0, [rbx]
    movss xmm1, [rbx+4]
    cmp dword ptr [rbx+8], 0
    je 61f
    add rbx, 12
    call seg_to
    jmp 6b
61: # a control point: the curve ends at the next point, or halfway to the next control
    add rbx, 12
    cmp rbx, r15
    ja 63f
    movss xmm2, [rbx]
    movss xmm3, [rbx+4]
    cmp dword ptr [rbx+8], 0
    je 62f
    add rbx, 12
    call quad_to
    jmp 6b
62: addss xmm2, xmm0
    mulss xmm2, [f_half2]
    addss xmm3, xmm1
    mulss xmm3, [f_half2]
    call quad_to
    jmp 6b
63: movss xmm2, [rbp+v1]
    movss xmm3, [rbp+v1+4]
    call quad_to
    jmp 8f
7:  movss xmm0, [rbp+v1]
    movss xmm1, [rbp+v1+4]
    call seg_to
8:  lea r13d, [r14+1]
    jmp 2b
9:  done

# ---- heights ----
# The flat tops of small letters and of capitals come to lie on whole pixels, so that they are sharp. The rest is stretched along.
.section .bss
.balign 4
z_xh: .skip 4
z_xto: .skip 4
z_cap: .skip 4
z_capto: .skip 4
z_over: .skip 4
z_low: .skip 4
z_mid: .skip 4
# rdi: font, xmm0: its size, xmm1: pixels of a unit. Changes xmm0 to xmm3.
leaf find_zones
    movss xmm2, xmm0
    mulss xmm2, [f_over]
    movss [z_over], xmm2
    cvtsi2ss xmm2, dword ptr [rdi+FONT_XH]
    mulss xmm2, xmm1
    movss [z_xh], xmm2
    cvtss2si eax, xmm2
    cvtsi2ss xmm3, eax
    movss [z_xto], xmm3
    cvtsi2ss xmm2, dword ptr [rdi+FONT_CAP]
    mulss xmm2, xmm1
    movss [z_cap], xmm2
    cvtss2si eax, xmm2
    cvtsi2ss xmm3, eax
    movss [z_capto], xmm3
    ret
# xmm0: a height → xmm0. Changes xmm1 to xmm3.
leaf to_zone
    movss xmm1, [z_xh]
    xorps xmm2, xmm2
    ucomiss xmm1, xmm2
    je 9f
    ucomiss xmm0, xmm2
    ja 2f
    # below the line: what reaches only a little over lies on it
    movss xmm3, xmm0
    addss xmm3, [z_over]
    ucomiss xmm3, xmm2
    jbe 1f
    movss xmm0, xmm2
    ret
1:  movss xmm0, xmm3
    subss xmm0, [z_over]
    ret
2:  ucomiss xmm0, xmm1
    ja 3f
    mulss xmm0, [z_xto]
    divss xmm0, xmm1
    ret
3:  movss xmm3, xmm1
    addss xmm3, [z_over]
    ucomiss xmm0, xmm3
    ja 4f
    movss xmm0, [z_xto]
    ret
4:  movss xmm2, [z_cap]
    ucomiss xmm0, xmm2
    ja 5f
    # between both
    subss xmm0, xmm3
    subss xmm2, xmm3
    movss xmm1, [z_capto]
    subss xmm1, [z_xto]
    mulss xmm0, xmm1
    divss xmm0, xmm2
    addss xmm0, [z_xto]
    ret
5:  addss xmm2, [z_over]
    ucomiss xmm0, xmm2
    ja 6f
    movss xmm0, [z_capto]
    ret
6:  subss xmm0, [z_cap]
    addss xmm0, [z_capto]
9:  ret

# ---- the colour of text ----
# Light text on dark ground would look bolder than dark text on light: what is covered is corrected by the colour, as GPUI does it.
.section .rodata
.balign 4
g_x: .float 0.14806                 # for a gamma of 1.8
g_y: .float -0.89459
g_z: .float 1.47597
g_w: .float -0.32467
g_r: .float 0.30
g_g: .float 0.59
g_b: .float 0.11
g_34: .float 0.75
g_255: .float 255
g_i255: .float 0.00392156862745098
# edi: colour: fills `lut`
leaf make_lut
    cmp edi, [lut_color]
    jne 1f
    ret
1:  mov [lut_color], edi
    movzx eax, dil
    cvtsi2ss xmm0, eax
    mulss xmm0, [g_b]
    mov eax, edi
    shr eax, 8
    movzx eax, al
    cvtsi2ss xmm1, eax
    mulss xmm1, [g_g]
    addss xmm0, xmm1
    mov eax, edi
    shr eax, 16
    movzx eax, al
    cvtsi2ss xmm1, eax
    mulss xmm1, [g_r]
    addss xmm0, xmm1
    mulss xmm0, [g_i255]            # how bright
    movss xmm1, [g_34]
    subss xmm1, xmm0
    mulss xmm1, [f_four]
    xorps xmm2, xmm2
    maxss xmm1, xmm2
    minss xmm1, [f_one2]            # k: more contrast for dark text
    movss xmm3, xmm0
    mulss xmm3, [g_x]
    addss xmm3, [g_y]
    movss xmm4, xmm0
    mulss xmm4, [g_z]
    addss xmm4, [g_w]
    movss xmm8, [f_one2]
    xor ecx, ecx
2:  cvtsi2ss xmm5, ecx
    mulss xmm5, [g_i255]
    # a (k + 1) / (a k + 1)
    movss xmm6, xmm1
    addss xmm6, xmm8
    mulss xmm6, xmm5
    movss xmm7, xmm5
    mulss xmm7, xmm1
    addss xmm7, xmm8
    divss xmm6, xmm7
    # a + a (1 - a) (b a + c)
    movss xmm5, xmm3
    mulss xmm5, xmm6
    addss xmm5, xmm4
    movss xmm7, xmm8
    subss xmm7, xmm6
    mulss xmm7, xmm6
    mulss xmm5, xmm7
    addss xmm6, xmm5
    maxss xmm6, xmm2
    minss xmm6, xmm8
    mulss xmm6, [g_255]
    cvtss2si eax, xmm6
    mov [lut+rcx], al
    inc ecx
    cmp ecx, 256
    jb 2b
    ret

# Writes a part of the line that was shaped. edi: x, esi: y of its upper edge, in units; edx: its first letter, ecx: the one behind the
# last
fn put_shaped, 8
    mov qword ptr [rbp+v6], 0       # a part from right to left: where it ends and begins
    mov r13d, edx
    mov r14d, ecx
    cvtsi2ss xmm0, edi
    subss xmm0, [sh_x+r13*4]
    movss [rbp+v0], xmm0
    # the line the letters stand on: in the middle of the row, on a whole pixel
    mov eax, [ts_font]
    imul ebx, eax, FONT_BYTES
    add ebx, offset fonts
    mov eax, [rbx+FONT_ASC]
    sub eax, [rbx+FONT_DESC]
    cvtsi2ss xmm1, eax
    cvtsi2ss xmm2, dword ptr [ts_size]
    mulss xmm1, xmm2
    cvtsi2ss xmm2, dword ptr [rbx+FONT_UPEM]
    divss xmm1, xmm2
    cvtsi2ss xmm2, dword ptr [ts_line]
    addss xmm1, xmm2
    mulss xmm1, [f_half2]
    cvtsi2ss xmm2, esi
    addss xmm1, xmm2
    mulss xmm1, [px_unit]
    subss xmm1, [f_half2]
    movss xmm0, xmm1
    call floor_int
    # (half a pixel goes down to the lower number, as in GPUI)
    cvtsi2ss xmm1, eax
    ucomiss xmm1, xmm0
    jae 1f
    inc eax
1:  mov [rbp+v1], eax
    cvtsi2ss xmm0, dword ptr [ts_size]
    mulss xmm0, [px_unit]
    mulss xmm0, [f64]
    cvtss2si eax, xmm0
    mov [rbp+v2], eax               # size in 64ths of a pixel
    mov edi, [ts_color]
    call tint
    mov [rbp+v3], eax
    mov edi, eax
    or edi, 0xff000000
    call make_lut
    # nothing of it to be seen?
    mov eax, [rbp+v1]
    mov ecx, [rbp+v2]
    shr ecx, 6
    lea edx, [rax+rcx]
    cmp edx, [clip+4]
    jl 9f
    sub eax, ecx
    sub eax, ecx
    cmp eax, [clip+12]
    jg 9f
2:  cmp r13d, r14d
    jae 9f
    cmp r13d, [rbp+v6]
    jb 23f
    cmp byte ptr [sh_goes+r13], 1
    je 21f
    movss xmm0, [sh_x+r13*4]
    jmp 24f
21: # as far as the last such letter before one that goes the other way
    mov [rbp+v6+4], r13d
    mov eax, r13d
22: inc eax
    mov [rbp+v6], eax
221: cmp eax, r14d
    jae 23f
    movzx ecx, byte ptr [sh_goes+rax]
    cmp ecx, 1
    je 22b
    inc eax
    cmp ecx, 2
    je 221b
23: mov eax, [rbp+v6]
    movss xmm0, [sh_x+rax*4]
    mov eax, [rbp+v6+4]
    addss xmm0, [sh_x+rax*4]
    subss xmm0, [sh_x+r13*4+4]
24: addss xmm0, [rbp+v0]
    mulss xmm0, [px_unit]
    mulss xmm0, [f_four]
    cvtss2si eax, xmm0              # quarters of a pixel
    mov edx, eax
    and edx, 3
    sar eax, 2
    mov [rbp+v4], eax
    cmp eax, [clip+8]
    jl 25f
    cmp r13d, [rbp+v6]
    jae 9f                          # (the rest is further right)
25: mov edi, [sh_glyph+r13*4]
    mov esi, [rbp+v2]
    call letter
    inc r13d
    test rax, rax
    jz 2b
    mov rbx, rax
    mov eax, [rbp+v4]
    add eax, [rbx+GL_LEFT]
    mov [rbp+v5], eax
    mov r12d, [rbp+v1]
    add r12d, [rbx+GL_TOP]
    lea r15, [rbx+GL_BITS]
    mov eax, [rbx+GL_HIGH]
    mov [rbp+v5+4], eax
3:  mov ecx, [rbx+GL_WIDE]
    xor eax, eax
4:  movzx edx, byte ptr [r15+rax]
    movzx edx, byte ptr [lut+rdx]
    mov [letter_row+rax], dl
    inc eax
    cmp eax, ecx
    jb 4b
    add r15, rcx
    mov edi, r12d
    mov esi, [rbp+v5]
    mov edx, ecx
    mov ecx, [rbp+v3]
    mov r8d, offset letter_row
    call mask_row
    inc r12d
    dec dword ptr [rbp+v5+4]
    jnz 3b
    jmp 2b
9:  done
.section .bss
.balign 16
letter_row: .skip 1040
.globl px_unit
px_unit: .skip 4                    # pixels of a unit
