# For the display layer: the files that stand between Xwayland and the desktop. See relay.s.
.include "wl.inc"
.set OWN_IDS, 16384                 # objects with lower numbers are Xwayland's

# ---- what Xwayland's objects are ----
.set K_DISPLAY, 1
.set K_REGISTRY, 2
.set K_COMPOSITOR, 3
.set K_SURFACE, 4
.set K_REGION, 5
.set K_SHM, 6
.set K_POOL, 7
.set K_BUFFER, 8
.set K_SEAT, 9
.set K_POINTER, 10
.set K_KEYBOARD, 11
.set K_TOUCH, 12
.set K_OUTPUT, 13
.set K_RELATIVES, 14
.set K_RELATIVE, 15
.set K_CONSTRAINTS, 16
.set K_LOCKED, 17
.set K_CONFINED, 18
.set K_DMABUF, 19
.set K_PARAMS, 20
.set K_FEEDBACK, 21
.set K_DRM, 22
.set K_SYNCS, 23
.set K_SYNC, 24
.set K_TIMELINE, 25
.set K_CALLBACK, 26
.set K_SHELL, 27                    # these two are only between Xwayland and us
.set K_LINK, 28
.set K_COUNT, 29

# ---- a surface ----
.set S_NEXT, 0
.set S_WIN, 8                       # the X window it shows
.set S_OUT, 16                      # the screen it is on
.set S_BAR, 24                      # the title bar we draw for it
.set S_ID, 32
.set S_VIEW, 36
.set S_FRAC, 40
.set S_SCALE, 44                    # of the screen, in 120ths
.set S_LO, 48                       # what Xwayland numbers it with
.set S_HI, 52
.set S_LINKED, 56                   # it has said so
.set S_BW, 60                       # size of the picture on it, 0: none
.set S_BH, 64
.set S_LAST, 68                     # that picture
.set S_CURSOR, 72                   # it is a pointer: over a window of this scale
.set S_ROLE, 76
.set S_XDG, 80
.set S_TOP, 84                      # its xdg_toplevel or xdg_popup
.set S_POS, 88                      # its xdg_positioner
.set S_READY, 92                    # the desktop has said how large it is to be
.set S_PEND, 96                     # it is saying so
.set S_PX, 100
.set S_PY, 104
.set S_PW, 108
.set S_PH, 112
.set S_HOLD, 116                    # a picture waits for that
.set S_HB, 120
.set S_HX, 124
.set S_HY, 128
.set S_FRAME, 132                   # and a question when it was shown
.set S_STATE, 136                   # what the desktop says about it
.set S_ABOVE, 140                   # of a popup: how much of the title bar is above the window it belongs to
.set S_SHOWN, 144                  # there is a picture on it, as far as the desktop knows
.set S_BYTES, 152

.set TOPLEVEL, 1
.set POPUP, 2
.set FULLSCREEN, 1
.set MAXIMIZED, 2
.set ACTIVE, 4

# ---- an X window ----
.set W_SURF, 0
.set W_ID, 8
.set W_MAPPED, 12
.set W_X, 16
.set W_Y, 20
.set W_W, 24
.set W_H, 28
.set W_OX, 32                       # where its screen begins
.set W_OY, 36
.set W_KIND, 40                     # TOPLEVEL, POPUP or SPLASH
.set W_FREE, 44                     # it does not want to be managed (override-redirect)
.set W_INPUT, 48                    # it takes the keyboard
.set W_TAKES, 52                    # it wants to be told, and takes it then
.set W_HINTS, 56                    # 1: it has a least size, 2: a greatest
.set W_MINW, 60
.set W_MINH, 64
.set W_MAXW, 68
.set W_MAXH, 72
.set W_GROUP, 76
.set W_PARENT, 80
.set W_DECOR, 84                    # 0: it has not said, 1: it draws its own title bar, 2: it wants one
.set W_STARTMAX, 88
.set W_LO, 92
.set W_HI, 96
.set W_LINKED, 100
.set W_CLICK, 104                   # number of the last click on it
.set W_CLICKED, 108
.set W_HELD, 112                    # the button is still down
.set W_MOVES, 116                   # how often it has tried to move since
.set W_TOKEN, 120                   # what lets it come up in front
.set W_NAMED, 136                   # 0: no title, 1: WM_NAME, 2: _NET_WM_NAME
.set W_TITLE_LEN, 140
.set W_CLASS_LEN, 144               # -1: none
.set W_DELETES, 148                 # it closes when it is asked to
.set W_NEXT, 152
.set W_TITLE, 160
.set W_CLASS, 672
.set W_BYTES, 1184
.set TEXTS, 511                     # the longest title or class
.set SPLASH, 3

# ---- a screen ----
.set O_ID, 0                        # Xwayland's object, 0: gone
.set O_NAME, 4                      # what the display server calls it
.set O_KNOWN, 8                     # it has said where it is
.set O_X, 12
.set O_Y, 16
.set O_W, 20                        # pixels
.set O_H, 24
.set O_SCALE, 28                    # in 120ths, 0: not known
.set O_RANDR, 32                    # what X calls it
.set O_LABEL_LEN, 36
.set O_LABEL, 40
.set O_SAID_LEN, 104
.set O_SAID, 108                    # where it is, as the display server has said it
.set O_BYTES, 384
.set OUTS, 16

# ---- a title bar, and the edges a window can be resized by ----
.set B_OF, 0                        # the surface it belongs to
.set B_NEXT, 8
.set B_BARS, 16                     # the bar: surface, subsurface, viewport, whether it is shown
.set B_EDGES, 32                    # the same for the border
.set B_FIXED, 48                    # the window has one size only
.set B_WIDE, 52
.set B_HIGH, 56
.set B_OVER, 60                     # the button under the pointer, and the one that is pressed
.set B_PRESSED, 64
.set B_CLICKS, 68                   # there was one click
.set B_CLICKED, 72                  # when
.set BAR_BYTES, 80
.set PIECE_SURF, 0
.set PIECE_SUB, 4
.set PIECE_VIEW, 8
.set PIECE_SHOWN, 12
.set BAR_HIGH, 28
.set EDGE, 10

# ---- X ----
.macro each_atom do
    \do WL_SURFACE_SERIAL
    \do WM_PROTOCOLS
    \do WM_TAKE_FOCUS
    \do WM_DELETE_WINDOW
    \do WM_STATE
    \do WM_S0
    \do WM_CHANGE_STATE
    \do _NET_WM_CM_S0
    \do _NET_SUPPORTING_WM_CHECK
    \do _NET_WM_NAME
    \do _NET_WM_STATE
    \do _NET_WM_STATE_FULLSCREEN
    \do _NET_WM_STATE_MAXIMIZED_VERT
    \do _NET_WM_STATE_MAXIMIZED_HORZ
    \do _NET_ACTIVE_WINDOW
    \do _NET_SUPPORTED
    \do _NET_WM_MOVERESIZE
    \do _MOTIF_WM_HINTS
    \do UTF8_STRING
    \do CLIPBOARD
    \do TARGETS
    \do SAVE_TARGETS
    \do MULTIPLE
    \do TIMESTAMP
    \do INCR
    \do _XSETTINGS_S0
    \do _XSETTINGS_SETTINGS
    \do _clipboard_targets
    \do _primary_targets
    \do _clipboard_data
    \do _primary_data
    \do _NET_WM_WINDOW_TYPE
    \do _NET_WM_WINDOW_TYPE_NORMAL
    \do _NET_WM_WINDOW_TYPE_DIALOG
    \do _NET_WM_WINDOW_TYPE_UTILITY
    \do _NET_WM_WINDOW_TYPE_SPLASH
    \do _NET_WM_WINDOW_TYPE_MENU
    \do _NET_WM_WINDOW_TYPE_POPUP_MENU
    \do _NET_WM_WINDOW_TYPE_DROPDOWN_MENU
    \do _NET_WM_WINDOW_TYPE_TOOLTIP
    \do _NET_WM_WINDOW_TYPE_DND
    \do _NET_WM_WINDOW_TYPE_COMBO
.endm
.set atom_at, 0
.macro atom_place name
    .set A\name, atom_at            # (in the table `atoms`)
    .set atom_at, atom_at+4
.endm
each_atom atom_place
.set ATOMS, atom_at/4
# those that X has from the start
.set X_ATOM, 4
.set X_CURSOR, 8
.set X_INTEGER, 19
.set X_PRIMARY, 1
.set X_RESOURCE_MANAGER, 23
.set X_STRING, 31
.set X_WINDOW, 33
.set X_WM_CLASS, 67
.set X_WM_HINTS, 35
.set X_WM_NAME, 39
.set X_WM_NORMAL_HINTS, 40
.set X_WM_SIZE_HINTS, 41
.set X_WM_TRANSIENT_FOR, 68

# A request to X: a number for what is asked, a byte, and numbers: xr 8, 0, [rbx+W_ID]. eax afterwards: its place in the queue, for
# x_reply. All other registers stay as they are, but edi.
.macro xr_begin code, more=0
    mov edi, \code
    .ifnc \more,0
    or edi, (\more)<<8
    .endif
    call x_begin
.endm
.macro xr_end
    call x_end
.endm
.macro xr code, more, a, b, c, d, e, f, g, h
    xr_begin "\code", "\more"
    .irp each, "\a", "\b", "\c", "\d", "\e", "\f", "\g", "\h"
    .ifnb \each
    mov edi, \each
    call x_num
    .endif
    .endr
    call x_end
.endm
