# For the files that draw the window. Measures are in units: 64 are a pixel of the design, whatever the scale of the screen is.
.set U, 64
.set WINDOW_RADIUS, 14*U
.set PANEL_RADIUS, 12*U
.set RADIUS, 8*U
.set SHADOW, 14*U
.set TOP_BAR, 56*U
.set TOOLBAR, 46*U
.set ROW, 42*U
.set SIDEBAR, 208*U
.set DETAILS, 272*U
.set ROUND, 0x7ffffff               # a radius of half the height

# ---- colours: places in `pal` ----
.set P_WINDOW, 0
.set P_CONTENT, 4
.set P_CARD, 8
.set P_RAISED, 12
.set P_BORDER, 16
.set P_DIVIDER, 20
.set P_SHINE, 24
.set P_TEXT, 28
.set P_TEXT2, 32
.set P_TEXT3, 36
.set P_HOVER, 40
.set P_PRESSED, 44
.set P_ACCENT, 48
.set P_ONFILL, 52                   # text on an accent or danger fill
.set P_DANGER, 56
.set P_WARN, 60
.set P_SCRIM, 64
.set P_COUNT, 17

.set REGULAR, 0
.set MEDIUM, 1
.set SEMIBOLD, 2

# ---- icons ----
.set I_SEARCH, 0
.set I_TRASH, 1
.set I_LOCK, 2
.set I_X, 3
.set I_MINUS, 4
.set I_SQUARE, 5
.set I_RESTORE, 6
.set I_REFRESH, 7
.set I_UP, 8
.set I_DOWN, 9
.set I_GRID, 10
.set I_PACKAGE, 11
.set I_DIAMONDS, 12
.set I_LAYERS, 13
.set I_WINDOW, 14
.set I_FOLDER, 15
.set I_TERMINAL, 16
.set I_SETTINGS, 17
.set I_PANEL, 18
.set I_ALERT, 19
.set I_INFO, 20
.set I_CHECK, 21
.set I_LOADER, 22
.set I_CONTRAST, 23
.set I_SPARKLES, 24
.set I_SCALING, 25
.set I_UPDATE, 26
.set I_CHECKED, 27
.set I_COUNT, 28

# ---- something that can be clicked ----
.set Z_X0, 0                        # pixels
.set Z_Y0, 4
.set Z_X1, 8
.set Z_Y1, 12
.set Z_DO, 16                       # what a click does: called with Z_ARG in rdi
.set Z_ARG, 24
.set Z_FLAGS, 32
.set Z_CURSOR, 36
.set Z_TIP, 40
.set Z_BYTES, 64
.set Z_TAB, 1                       # the keyboard can get there
.set Z_WALL, 2                      # nothing behind it can be reached
.set Z_FIELD, 4                     # the text field
.set Z_BAR, 8                       # the window is moved by it
.set Z_SCROLL, 16                   # a list: the wheel moves it, Z_ARG is where its place is kept

.set C_ARROW, 0
.set C_HAND, 1
.set C_TEXT, 2
.set C_NS, 3
.set C_EW, 4
.set C_NWSE, 5
.set C_NESW, 6
.set C_COUNT, 7

# what `zone` says about where it was called for
.set HOT, 1
.set DOWN, 2
.set FOCUSED, 4

# ---- buttons with words ----
.set PLAIN, 0
.set ACCENT, 1
.set DANGER, 2
.set OFF, 4                         # it cannot be pressed now

# ---- the box that is worked on ----
.macro at x, y, w, h                 # registers or numbers
    mov dword ptr [bx_x], \x
    mov dword ptr [bx_y], \y
    mov dword ptr [bx_w], \w
    mov dword ptr [bx_h], \h
.endm
.macro keep_box to                  # 16 bytes
    movups xmm0, [bx_x]
    movups [\to], xmm0
.endm
.macro take_box from
    movups xmm0, [\from]
    movups [bx_x], xmm0
.endm
.macro fill color, radius=0
    mov edi, [pal+\color]
    mov esi, \radius
    call box_fill
.endm
.macro edge color, radius=0
    mov edi, [pal+\color]
    mov esi, \radius
    call box_edge
.endm
.macro style size, weight, color
    mov dword ptr [ts_size], \size
    mov dword ptr [ts_font], \weight
    mov eax, [pal+\color]
    mov [ts_color], eax
.endm
.macro line_height h
    mov dword ptr [ts_line], \h
.endm
# text at x, y (the upper edge of its line)
.macro put_lit x, y, text
    mov edx, \x
    mov ecx, \y
    lit rdi, rsi, "\text"
    call put
.endm

# ---- pages ----
.set F_ALL, 0
.set F_UPDATES, 1
.set F_FROM, 2                      # and the source
.set F_CLI, 7
.set F_SCALED, 8
.set F_COUNT, 9

# ---- what a job looks like in the window ----
.set W_KIND, 0                      # W_DELETE…, 0: free
.set W_KEY, 8
.set W_APP, 24
.set W_PLAN, 32
.set W_TICKED, 40                   # list of paths, 0: keep the data
.set W_JOB, 48                      # the process that does it, 0 while it waits
.set W_STOPPING, 56
.set W_ORDER, 64
.set W_BYTES, 128
.set W_DELETE, 1
.set W_UPDATE, 2
.set W_ALL, 3
.set WORKS, 64

# ---- a notice in the corner ----
.set N_ID, 0
.set N_TITLE, 8
.set N_TEXT, 24
.set N_FAILED, 40
.set N_TRASH, 48
.set N_UNTIL, 56                    # when it leaves by itself, 0: never
.set N_BYTES, 64
.set NOTICES, 3
