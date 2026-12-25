# Shared by every file: how functions, strings and calls are written here. See README.md, "How the code is written".
.intel_syntax noprefix

# ---- functions ----
# fn NAME, LOCALS: a function with a frame. rbx, rbp and r12 to r15 belong to whoever calls; `done` gives them back.
# Its locals are the quadwords [rbp+v0], [rbp+v1], …
.set v0, -48
.set v1, -56
.set v2, -64
.set v3, -72
.set v4, -80
.set v5, -88
.set v6, -96
.set v7, -104
.set v8, -112
.set v9, -120
.set v10, -128
.set v11, -136
.set v12, -144
.set v13, -152
.set v14, -160
.set v15, -168
.set v16, -176
.set v17, -184
.set v18, -192
.set v19, -200
.set v20, -208
.set v21, -216
.set v22, -224
.set v23, -232

.macro fn name, locals=0
    .section .text.\name, "ax", @progbits
    .globl \name
    .type \name, @function
    .p2align 4
\name:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, ((\locals*8 + 40 + 15) & -16) - 40
.endm

# Leaves the function. The flags stay as they are, so a yes or no can be told by them.
.macro done
    lea rsp, [rbp-40]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
.endm

# A small function without a frame.
.macro leaf name
    .section .text.\name, "ax", @progbits
    .globl \name
    .type \name, @function
    .p2align 4
\name:
.endm

.macro yes
    mov eax, 1
    test eax, eax
    done
.endm
.macro no
    xor eax, eax
    xor edx, edx
    done
.endm

# After a function that answers yes or no.
.macro jyes to
    jnz \to
.endm
.macro jno to
    jz \to
.endm

# ---- calls ----
.macro put_arg reg, from
    .ifnb \from
    .ifnc \reg,\from
    .ifc \from,0
    xor \reg, \reg
    .else
    mov \reg, \from
    .endif
    .endif
    .endif
.endm
# inv FUNCTION, ARGUMENTS…: at most six, none of which may be a register an earlier one has filled.
.macro inv name, a, b, c, d, e, f
    put_arg rdi, "\a"
    put_arg rsi, "\b"
    put_arg rdx, "\c"
    put_arg rcx, "\d"
    put_arg r8, "\e"
    put_arg r9, "\f"
    call \name
.endm

# ---- strings: always a place and a length ----
.macro lit p, l, text
    .pushsection .rodata.text, "a", @progbits
771: .ascii "\text"
772: .byte 0
    .popsection
    mov \p, offset 771b
    mov \l, 772b-771b
.endm
# Whether P, L is TEXT: jumps to TO if it is.
.macro if_is p, l, text, to
    .pushsection .rodata.text, "a", @progbits
771: .ascii "\text"
772: .byte 0
    .popsection
    put_arg rdi, "\p"
    put_arg rsi, "\l"
    cmp rsi, 772b-771b
    jne 773f
    mov edx, offset 771b
    mov ecx, 772b-771b
    call str_eq
    jnz \to
773:
.endm
.macro if_starts p, l, text, to
    mov rdi, \p
    mov rsi, \l
    lit rdx, rcx, "\text"
    call str_starts
    jnz \to
.endm
.macro if_ends p, l, text, to
    mov rdi, \p
    mov rsi, \l
    lit rdx, rcx, "\text"
    call str_ends
    jnz \to
.endm
.macro if_has p, l, text, to
    mov rdi, \p
    mov rsi, \l
    lit rdx, rcx, "\text"
    call str_has
    jnz \to
.endm
# Text being put together: see text.s.
.macro say_ text
    lit rdi, rsi, "\text"
    call sb_str
.endm
.macro say_str p, l
    mov rdi, \p
    mov rsi, \l
    call sb_str
.endm
.macro arg_lit text
    lit rdi, rsi, "\text"
    call argv_add
.endm
.macro arg_str p, l
    mov rdi, \p
    mov rsi, \l
    call argv_add
.endm
# Loads and stores a string kept in memory.
.macro ldstr p, l, at:vararg
    mov \p, [\at]
    mov \l, [\at+8]
.endm
.macro ststr at, p, l
    mov [\at], \p
    mov [\at+8], \l
.endm

.macro sys number
    mov eax, \number
    syscall
.endm

# ---- lists ----
.set VEC_AT, 0          # where its items are
.set VEC_LEN, 8         # how many there are
.set VEC_CAP, 16
.set VEC_EACH, 24       # bytes of one
.set VEC_SIZE, 32

# ---- an application ----
.set APP_KEY, 0
.set APP_NAME, 16
.set APP_SUMMARY, 32
.set APP_VERSION, 48
.set APP_SOURCE, 64
.set APP_IDENT, 72      # package, Flatpak id, snap or file
.set APP_BRANCH, 88
.set APP_SYSTEM, 104
.set APP_FILES, 112     # list: files of a program installed by hand
.set APP_SIZE, 144      # bytes, -1 while unknown
.set APP_CHANGED, 152   # seconds since 1970, -1 while unknown
.set APP_ICON, 160
.set APP_LAUNCHERS, 176 # list
.set APP_PROGRAMS, 208  # list
.set APP_TOKENS, 240    # list
.set APP_CLI, 272
.set APP_LOCKED, 280
.set APP_NOTE, 296
.set APP_SCALABLE, 312
.set APP_PERCENT, 320
.set APP_REACH, 328
.set APP_UPDATE, 336    # an offer, or 0
.set APP_NAMED, 344     # the launcher it is named after
.set APP_LOWER, 352     # its name in lower case
.set APP_PICTURE, 368   # its icon, drawn
.set APP_RANK, 384        # how well it answers the search
.set APP_BYTES, 392

.set DEBIAN, 0
.set FLATPAK, 1
.set SNAP, 2
.set APPIMAGE, 3
.set MANUAL, 4

# ---- a launcher ----
.set LAU_PATH, 0
.set LAU_ID, 16
.set LAU_NAME, 32
.set LAU_COMMENT, 48
.set LAU_ICON, 64
.set LAU_EXEC, 80       # list of words
.set LAU_PERCENT, 112   # 0: no scale of its own
.set LAU_REACH, 120     # 0 app, 1 screen
.set LAU_ORIGINAL, 128
.set LAU_TERMINAL, 144
.set LAU_CLASS, 152
.set LAU_FLATPAK, 168
.set LAU_SNAP, 184
.set LAU_VISIBLE, 200
.set LAU_PROGRAM, 208
.set LAU_REAL, 224
.set LAU_FOREIGN, 240   # its scale was set by the other App Manager
.set LAU_BYTES, 256

# ---- something that can be updated ----
.set OFF_KEY, 0
.set OFF_NAME, 16
.set OFF_SOURCE, 32
.set OFF_OLD, 40
.set OFF_NEW, 56
.set OFF_DOWNLOAD, 72   # bytes, -1 when not known
.set OFF_BYTES, 80

# ---- a program that was started ----
.set PROC_PID, 0
.set PROC_OUTFD, 8
.set PROC_ERRFD, 16
.set PROC_INFD, 24
.set PROC_OUT, 32       # what it said
.set PROC_ERR, 48
.set PROC_STATUS, 64    # 0 to 255, or 256 and more when a signal ended it
.set PROC_BYTES, 80
.set P_IN, 1            # we write to it
.set P_CUTF8, 2         # LC_ALL=C.UTF-8
.set P_CLANG, 4         # LC_ALL=C
.set P_GROUP, 8         # in a process group of its own
.set P_QUIET, 16        # what it says goes nowhere

# ---- tables of words ----
# strs NAME, "…", …: places and lengths, ended by a zero
.macro strs name, list:vararg
    .section .rodata.\name, "a", @progbits
    .balign 8
    .globl \name
\name:
    .irp word, \list
    .pushsection .rodata.text, "a", @progbits
771: .ascii "\word"
772: .byte 0
    .popsection
    .quad 771b, 772b-771b
    .endr
    .quad 0, 0
.endm

# ---- what went wrong: `error` says it in words ----
.macro fail_ text
    lit rax, rdx, "\text"
    ststr error, rax, rdx
    no
.endm

# ---- a folder's contents, see read_dir ----
.set DIR_KIND, 16
.set DIR_BYTES, 24

# ---- a Debian package ----
.set PKG_NAME, 0
.set PKG_VERSION, 16
.set PKG_SUMMARY, 32
.set PKG_SECTION, 48
.set PKG_PRIORITY, 64
.set PKG_ARCH, 80
.set PKG_MORE, 96       # its second architecture, if there is one
.set PKG_PROVIDES, 112  # list
.set PKG_NEEDS, 144     # list
.set PKG_SIZE, 176
.set PKG_ESSENTIAL, 184
.set PKG_CONFFILES, 192
.set PKG_GONE, 200      # goes with the one asked about
.set PKG_BYTES, 208

# ---- what the list needs to know about a package ----
.set FACT_SUMMARY, 0
.set FACT_VERSION, 16
.set FACT_LOCKED, 32
.set FACT_SIZE, 48
.set FACT_CHANGED, 56
.set FACT_BYTES, 64

# ---- data an application left ----
.set LEFT_PATH, 0
.set LEFT_SIZE, 16      # bytes, -1 until somebody asked
.set LEFT_SURE, 24      # sure enough to be ticked to begin with
.set LEFT_NOTE, 32      # why it is not, for the user to judge
.set LEFT_BYTES, 48

# ---- what removing an application would do ----
.set PLAN_ALSO, 0       # list of other packages that have to go with it
.set PLAN_REMOVE, 8     # everything apt would do; the root helper refuses to do anything else
.set PLAN_INSTALL, 16
.set PLAN_FILES, 24     # program files, launchers, links and icons in the home folder that go to the Trash with the application
.set PLAN_SYSTEM, 32    # launchers in system folders that no package owns
.set PLAN_DATA, 40      # list of what it left
.set PLAN_PURGES, 48    # deleting the data too also deletes, for good, what its packages keep outside the home folder
.set PLAN_RUNNING, 56
.set PLAN_BYTES, 64

# ---- a job: work done by a process of its own, which tells the window here how far it is ----
.set JOB_DONE, 0
.set JOB_OK, 8
.set JOB_RESULT, 16
.set JOB_ERROR, 24
.set JOB_FAILURE, 40    # NOT_ALLOWED…
.set JOB_STEP, 48       # what it is at
.set JOB_CANSTOP, 64
.set JOB_PERCENT, 72    # in tenths, -1 when it is not known
.set JOB_STOP, 80       # the window wants it to stop
.set JOB_PIPE, 88
.set JOB_HALF, 96       # a first part of the result is there
.set JOB_BYTES, 128

.set FAILED, 0
.set NOT_ALLOWED, 1     # the password prompt was closed or refused; nothing changed
.set STOPPED, 2         # the user broke it off
.set P_ROOT, 32         # with root's identity in full, not half of the user's

# ---- what the sources of updates said ----
.set CHK_KNOWN, 0       # somebody was asked
.set CHK_AT, 8          # in seconds since 1970
.set CHK_STAMP, 16      # changes when something was installed, or when there are new package lists
.set CHK_OFFERS, 24     # list
.set CHK_HELD, 56       # list: keys of what has a newer version that apt does not install yet
.set CHK_ORPHANS, 88    # list: keys of what no package source has
.set CHK_PROBLEM, 120   # why there is no (full) answer
.set CHK_BYTES, 136

# Ends a function with `no` and this as what went wrong.
.macro failed_ text
    lit rdi, rsi, "\text"
    call set_failed
    no
.endm

# ---- a value as `gdbus` prints it, see gvariant.s ----
.set GV_KIND, 0         # ( [ { ' 1 t f: tuple, array, dictionary, text, number, true, false
.set GV_NUM, 8          # number, in double precision
.set GV_TEXT, 16        # text, or a number as it was written
.set GV_ITEMS, 32       # list of values; a dictionary has its keys and values in turn
.set GV_BYTES, 64
