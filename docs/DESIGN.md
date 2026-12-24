# App Manager design system

The look is studied from [RustyFiles](https://github.com/gelenmedya/rustyfiles) (its screenshots and palette notes, MIT). The code here is our own.
Values live in [`theme.rs`](../crates/app/src/theme.rs); this page says why they are what they are.

## What was taken from RustyFiles

| Seen there | Here |
|---|---|
| One dark pane of glass over the wallpaper, bright where light catches the rim | `glass.rs`: the wallpaper, blurred, bent and lit along the window's edge |
| Hairline borders at 7 to 8 % white instead of filled boxes | `border`, `divider` |
| Content on an inset, slightly darker panel with rounded corners | `content` |
| A pill for the address bar | The search field |
| A lit glass pill on the selected sidebar row, flat text on the others | `ui::glass_pill` |
| Column headers, dense rows, a status bar with counts | The application list |
| A details pane on the right, label left and value right | The details pane |
| Settings as separate rounded rows with the control on the right | The Settings page |
| One accent colour, taken from the desktop | Read from the Zorin theme (`ZorinBlue`, `ZorinGrey`…) |

## Rules

1. **Red means deletion.** Nothing else is red: not badges, not counts, not the accent. A row's delete icon is grey until the pointer is on it.
2. **Say what will happen before it does.** Everything that goes with an application is listed in the dialog, by name, before the button works.
3. **Unsure is unticked.** Data matched by a similar name, or shared with another application, is shown but left alone.
4. **Text never sits on the bare wallpaper.** There is always a wash between them, dark enough for 4.5:1.
5. **The dialog holds the keyboard.** While it is open, Tab stays inside it, and Enter on its own deletes nothing.
6. **Movement only shows work in progress.** Nothing slides in for show.
7. **Say when a change counts.** A new display scale shows from the next start, so the text under it says that, and says to wait while the
   desktop has not noticed yet.
8. **One filled button per page.** Accent fills the one thing the page is for: *Update everything*, and *Update* in the details. The
   buttons in the rows are plain, or a long list would shout. Red stays with deletion.
9. **Never say more than is known.** “Up to date” needs an answer from the source. Without one, the page says who did not answer; and what
   nobody keeps count of says that instead of looking current.

## Colour

| Token | Dark | Light | For |
|---|---|---|---|
| `window` | `#0E0F11` 50 % | `#F1F2F4` 74 % | Wash over the glass |
| `content` | `#08090A` 36 % | `#FFFFFF` 52 % | The list and settings panel |
| `card` | `#1B1C1F` 97 % | `#FAFAFB` 98 % | Dialog, tooltips, notices |
| `raised` | white 5.5 % | white 70 % | Setting rows, buttons |
| `border` | white 9 % | black 9 % | Hairlines around things |
| `divider` | white 6.5 % | black 7 % | Hairlines between things |
| `text` | white 94 % | black 90 % | Names, values |
| `text_2` | white 68 % | black 64 % | Labels, columns |
| `text_3` | white 50 % | black 55 % | Hints, idle icons |
| `hover` / `pressed` | white 6 % / 10 % | black 4.5 % / 8 % | |
| `danger` | `#FF6B6B` | `#C62828` | Deletion |
| `warn` | `#F2B85A` | `#8A5A00` | Notices |
| `scrim` | black 52 % | `#1A1C20` 34 % | Behind the dialog |

## Shape and space

* Spacing steps: 4, 8, 12, 16, 24.
* Radii: window 14, panel and dialog 12, rows and buttons 8, pills round.
* Heights: top bar 56, toolbar 46, list row 42, sidebar row 34, status bar 32.
* Choices lie in a darker tray, the chosen one on lit glass. More than fit in a row stand in a grid of equal columns.
* Shadows only under what floats: the window, the dialog and notices.

## Type

The desktop's own interface font (Inter on Zorin OS).

| Use | Size / weight |
|---|---|
| Dialog title | 17 / 600 |
| Page title | 15 / 600 |
| Names, body | 13 / 400 to 500 |
| Columns, details | 12 / 400 |
| Section labels | 11 / 600 |

## Glass

GNOME gives applications no way to blur what is behind them, so the glass is made from the wallpaper itself, once per window size:

1. Crop the wallpaper to the window and blur it.
2. Calm it: highlights are capped in dark mode and shadows in light mode, so that no wallpaper washes the text out.
3. In the outer 30 px, sample a sharper copy through a curved displacement, as the edge of a thick pane would bend it.
4. Light the rim from the top left.
5. Add half a step of noise, or a dark blur shows bands.

It is worked out once in the background and then drawn as one image per frame. *Settings › Glass* also offers **Clear**, where the window is see-through (and blurred on desktops that
can, such as KDE and Hyprland), and **Solid**.
