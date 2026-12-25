# The built-in icons, from Lucide (ISC licence): lines two units wide in a square of 24. Circles and boxes are written as paths too.
.include "macros.inc"
.section .rodata
.balign 8
.globl icon_paths
icon_paths:
    .quad i_search, i_search_end-i_search
    .quad i_trash, i_trash_end-i_trash
    .quad i_lock, i_lock_end-i_lock
    .quad i_x, i_x_end-i_x
    .quad i_minus, i_minus_end-i_minus
    .quad i_square, i_square_end-i_square
    .quad i_restore, i_restore_end-i_restore
    .quad i_refresh, i_refresh_end-i_refresh
    .quad i_chevron_up, i_chevron_up_end-i_chevron_up
    .quad i_chevron_down, i_chevron_down_end-i_chevron_down
    .quad i_grid, i_grid_end-i_grid
    .quad i_package, i_package_end-i_package
    .quad i_diamonds, i_diamonds_end-i_diamonds
    .quad i_layers, i_layers_end-i_layers
    .quad i_window, i_window_end-i_window
    .quad i_folder, i_folder_end-i_folder
    .quad i_terminal, i_terminal_end-i_terminal
    .quad i_settings, i_settings_end-i_settings
    .quad i_panel_right, i_panel_right_end-i_panel_right
    .quad i_alert, i_alert_end-i_alert
    .quad i_info, i_info_end-i_info
    .quad i_check, i_check_end-i_check
    .quad i_loader, i_loader_end-i_loader
    .quad i_contrast, i_contrast_end-i_contrast
    .quad i_sparkles, i_sparkles_end-i_sparkles
    .quad i_scaling, i_scaling_end-i_scaling
    .quad i_update, i_update_end-i_update
    .quad i_check_circle, i_check_circle_end-i_check_circle
i_search:
    .ascii "M3 11a8 8 0 1 1 16 0a8 8 0 1 1 -16 0zM0 0m21 21-4.3-4.3"
i_search_end:
i_trash:
    .ascii "M3 6h18M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2M10 11v6M14 11v6"
i_trash_end:
i_lock:
    .ascii "M5 11h14a2 2 0 0 1 2 2v7a2 2 0 0 1 -2 2h-14a2 2 0 0 1 -2 -2v-7a2 2 0 0 1 2 -2zM7 11V7a5 5 0 0 1 10 0v4"
i_lock_end:
i_x:
    .ascii "M18 6 6 18M0 0m6 6 12 12"
i_x_end:
i_minus:
    .ascii "M5 12h14"
i_minus_end:
i_square:
    .ascii "M7 5h10a2 2 0 0 1 2 2v10a2 2 0 0 1 -2 2h-10a2 2 0 0 1 -2 -2v-10a2 2 0 0 1 2 -2z"
i_square_end:
i_restore:
    .ascii "M6 9h7a2 2 0 0 1 2 2v7a2 2 0 0 1 -2 2h-7a2 2 0 0 1 -2 -2v-7a2 2 0 0 1 2 -2zM9 5h9a2 2 0 0 1 2 2v8"
i_restore_end:
i_refresh:
    .ascii "M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8M21 3v5h-5M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 1"
    .ascii "6M8 16H3v5"
i_refresh_end:
i_chevron_up:
    .ascii "M0 0m18 15-6-6-6 6"
i_chevron_up_end:
i_chevron_down:
    .ascii "M0 0m6 9 6 6 6-6"
i_chevron_down_end:
i_grid:
    .ascii "M4.5 3h4a1.5 1.5 0 0 1 1.5 1.5v4a1.5 1.5 0 0 1 -1.5 1.5h-4a1.5 1.5 0 0 1 -1.5 -1.5v-4a1.5 1.5 0 0 1 1.5 -1.5zM"
    .ascii "15.5 3h4a1.5 1.5 0 0 1 1.5 1.5v4a1.5 1.5 0 0 1 -1.5 1.5h-4a1.5 1.5 0 0 1 -1.5 -1.5v-4a1.5 1.5 0 0 1 1.5 -1.5zM"
    .ascii "15.5 14h4a1.5 1.5 0 0 1 1.5 1.5v4a1.5 1.5 0 0 1 -1.5 1.5h-4a1.5 1.5 0 0 1 -1.5 -1.5v-4a1.5 1.5 0 0 1 1.5 -1.5z"
    .ascii "M4.5 14h4a1.5 1.5 0 0 1 1.5 1.5v4a1.5 1.5 0 0 1 -1.5 1.5h-4a1.5 1.5 0 0 1 -1.5 -1.5v-4a1.5 1.5 0 0 1 1.5 -1.5z"
i_grid_end:
i_package:
    .ascii "M11 21.73a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0"
    .ascii " 0 1 1.73zM12 22V12M0 0m3.3 7 8.7 5 8.7-5M0 0m7.5 4.27 9 5.15"
i_package_end:
i_diamonds:
    .ascii "M5.5 8.5 9 12l-3.5 3.500L2 12zM0 0m12 2 3.500 3.500L12 9 8.500 5.500zM18.500 8.500 22 12l-3.500 3.500L15 12zM0"
    .ascii " 0m12 15 3.500 3.500L12 22l-3.500-3.500z"
i_diamonds_end:
i_layers:
    .ascii "M12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83zM2"
    .ascii " 12a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 12M2 17a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0"
    .ascii " 0 1.65 0l8.58-3.9A1 1 0 0 0 22 17"
i_layers_end:
i_window:
    .ascii "M4 4h16a2 2 0 0 1 2 2v12a2 2 0 0 1 -2 2h-16a2 2 0 0 1 -2 -2v-12a2 2 0 0 1 2 -2zM2 9h20M6 6.500h.01M9.500 6.500"
    .ascii "h.01"
i_window_end:
i_folder:
    .ascii "M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 "
    .ascii "0 0 2 2Z"
i_folder_end:
i_terminal:
    .ascii "M0 0m4 17 6-6-6-6M12 19h8"
i_terminal_end:
i_settings:
    .ascii "M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 "
    .ascii "0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73"
    .ascii "l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.2"
    .ascii "5a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1"
    .ascii "-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4"
    .ascii "a2 2 0 0 0-2-2zM9 12a3 3 0 1 1 6 0a3 3 0 1 1 -6 0z"
i_settings_end:
i_panel_right:
    .ascii "M5 3h14a2 2 0 0 1 2 2v14a2 2 0 0 1 -2 2h-14a2 2 0 0 1 -2 -2v-14a2 2 0 0 1 2 -2zM15 3v18"
i_panel_right_end:
i_alert:
    .ascii "M0 0m21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3ZM12 9v4M12 17h.01"
i_alert_end:
i_info:
    .ascii "M2 12a10 10 0 1 1 20 0a10 10 0 1 1 -20 0zM12 16v-4M12 8h.01"
i_info_end:
i_check:
    .ascii "M20 6 9 17l-5-5"
i_check_end:
i_loader:
    .ascii "M21 12a9 9 0 1 1-6.219-8.56"
i_loader_end:
i_contrast:
    .ascii "M2 12a10 10 0 1 1 20 0a10 10 0 1 1 -20 0zM12 18a6 6 0 0 0 0-12v12z"
i_contrast_end:
i_sparkles:
    .ascii "M9.94 15.5A2 2 0 0 0 8.5 14.06l-6.14-1.58a.5.5 0 0 1 0-.96L8.5 9.94A2 2 0 0 0 9.94 8.5l1.58-6.14a.5.5 0 0 1 .9"
    .ascii "6 0L14.06 8.5A2 2 0 0 0 15.5 9.94l6.14 1.58a.5.5 0 0 1 0 .96L15.5 14.06a2 2 0 0 0-1.44 1.44l-1.58 6.14a.5.5 0 "
    .ascii "0 1-.96 0z"
i_sparkles_end:
i_scaling:
    .ascii "M12 3H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7M14 15H9v-5M16 3h5v5M21 3 9 15"
i_scaling_end:
i_update:
    .ascii "M2 12a10 10 0 1 1 20 0a10 10 0 1 1 -20 0zM0 0m16 12-4-4-4 4M12 16V8"
i_update_end:
i_check_circle:
    .ascii "M2 12a10 10 0 1 1 20 0a10 10 0 1 1 -20 0zM0 0m9 12 2 2 4-4"
i_check_circle_end:
