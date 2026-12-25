# What is written from right to left: which letters that are, and how Arabic ones look next to each other. (Unicode has a character for each of
# their looks, and fonts with Arabic letters have those too.)
.include "macros.inc"

# Of each letter: where its looks begin, counted from 0xfb00, and how many it has. 2: it only reaches over to the one before it. 4: to both.
# The looks: alone, at the end, at the start, in the middle.
.macro looks count, from:vararg
    .irp f, \from
    .word (\f-0xfb00) + (\count<<12)
    .endr
.endm
.section .rodata
.balign 2
letters:                            # from 0x621 on
    .word 0
    looks 2, 0xfe81, 0xfe83, 0xfe85, 0xfe87
    looks 4, 0xfe89
    looks 2, 0xfe8d
    looks 4, 0xfe8f
    looks 2, 0xfe93
    looks 4, 0xfe95, 0xfe99, 0xfe9d, 0xfea1, 0xfea5
    looks 2, 0xfea9, 0xfeab, 0xfead, 0xfeaf
    looks 4, 0xfeb1, 0xfeb5, 0xfeb9, 0xfebd, 0xfec1, 0xfec5, 0xfec9, 0xfecd
    .word 0, 0, 0, 0, 0
    .word 4<<12                     # the line that makes words longer: it has one look
    looks 4, 0xfed1, 0xfed5, 0xfed9, 0xfedd, 0xfee1, 0xfee5, 0xfee9
    looks 2, 0xfeed, 0xfeef
    looks 4, 0xfef1
.set LETTERS_LAST, 0x64a
.if (. - letters)/2 - (LETTERS_LAST - 0x621 + 1)
    .error "letters are missing"
.endif
.macro more code, count, from
    .word \code
    looks \count, \from
.endm
more_letters:                       # of Persian and Urdu
    more 0x679, 4, 0xfb66
    more 0x67e, 4, 0xfb56
    more 0x686, 4, 0xfb7a
    more 0x688, 2, 0xfb88
    more 0x691, 2, 0xfb8c
    more 0x698, 2, 0xfb8a
    more 0x6a4, 4, 0xfb6a
    more 0x6a9, 4, 0xfb8e
    more 0x6af, 4, 0xfb92
    more 0x6ba, 2, 0xfb9e
    more 0x6be, 4, 0xfbaa
    more 0x6c1, 4, 0xfba6
    more 0x6cc, 4, 0xfbfc
    more 0x6d2, 2, 0xfbae
    .word 0

# edi: a character → eax: its looks as above, 0: it reaches over to none
leaf looks_of
    lea ecx, [rdi-0x621]
    cmp ecx, LETTERS_LAST-0x621
    ja 1f
    movzx eax, word ptr [letters+rcx*2]
    ret
1:  mov edx, offset more_letters
2:  movzx eax, word ptr [rdx]
    test eax, eax
    jz 3f
    add rdx, 4
    cmp eax, edi
    jne 2b
    movzx eax, word ptr [rdx-2]
3:  ret
# eax: a character → yes if it is a sign above or below a letter. Keeps eax.
leaf is_mark
    cmp eax, 0x670
    je 1f
    lea ecx, [rax-0x64b]
    cmp ecx, 0x65f-0x64b
    ja 2f
1:  test rsp, rsp
    ret
2:  xor ecx, ecx
    ret

# The letter at r12 (the text ends at r13). edi: which one, edx: its bytes, esi: whether the one before reaches over to it
# → eax: what to write, edx: for how many bytes, ecx: whether it reaches over to the next
fn arabic, 2
    mov [rbp+v0], rdx
    mov r14d, edi
    mov r15d, esi
    call looks_of
    mov ebx, eax
    test eax, eax
    jnz 1f
    # signs stand between letters that reach over to each other
    mov eax, r14d
    call is_mark
    mov ecx, 0
    cmovnz ecx, r15d
    mov eax, r14d
    mov rdx, [rbp+v0]
    done
1:  add r12, [rbp+v0]
    mov qword ptr [rbp+v1], 0       # the letter that follows at once
2:  xor eax, eax
    cmp r12, r13
    jae 3f
    mov rdi, r12
    call utf8_get
    cmp qword ptr [rbp+v1], 0
    jne 21f
    mov [rbp+v1], eax
    mov [rbp+v1+4], edx
21: add r12, rdx
    call is_mark
    jyes 2b
    mov edi, eax
    call looks_of
3:  # eax: 0 if the next one does not reach over to this one
    test eax, eax
    setnz cl
    movzx ecx, cl
    mov eax, ebx
    shr eax, 12
    cmp eax, 4
    je 31f
    xor ecx, ecx
31: and ebx, 0xfff
    jz 5f
    # these two are written as one: lam and alef
    cmp r14d, 0x644
    jne 4f
    mov edi, [rbp+v1]
    xor eax, eax
    cmp edi, 0x622
    je 32f
    mov eax, 2
    cmp edi, 0x623
    je 32f
    mov eax, 4
    cmp edi, 0x625
    je 32f
    mov eax, 6
    cmp edi, 0x627
    jne 4f
32: lea eax, [rax+r15+0xfef5]
    mov edx, [rbp+v1+4]
    add rdx, [rbp+v0]
    xor ecx, ecx
    done
4:  lea eax, [r15+rcx*2]
    lea eax, [rbx+rax+0xfb00]
    mov rdx, [rbp+v0]
    done
5:  mov eax, r14d
    mov rdx, [rbp+v0]
    done

# edi: a character → eax: 0: it goes from left to right, 1: from right to left, 2: with what is around it
leaf goes
    cmp edi, 0x590
    jb 3f
    cmp edi, 0x8ff
    ja 1f
    # (their digits go from left to right)
    lea ecx, [rdi-0x660]
    cmp ecx, 10
    jb 8f
    lea ecx, [rdi-0x6f0]
    cmp ecx, 10
    jb 8f
    jmp 7f
1:  lea ecx, [rdi-0xfb1d]
    cmp ecx, 0xfdff-0xfb1d
    jbe 7f
    lea ecx, [rdi-0xfe70]
    cmp ecx, 0xfefc-0xfe70
    jbe 7f
    lea ecx, [rdi-0x2000]
    cmp ecx, 0x6f
    jbe 6f
    jmp 8f
3:  cmp edi, 0xbf
    ja 8f
    # (brackets would have to be turned round: they stay outside)
    .irp c, 0x28, 0x29, 0x3c, 0x3e, 0x5b, 0x5d, 0x7b, 0x7d
    cmp edi, \c
    je 8f
    .endr
    cmp edi, 0x7b
    jae 6f
    mov ecx, edi
    or ecx, 32
    sub ecx, 'a'
    cmp ecx, 26
    jb 8f
    lea ecx, [rdi-'0']
    cmp ecx, 10
    jb 8f
6:  mov eax, 2
    ret
7:  mov eax, 1
    ret
8:  xor eax, eax
    ret
