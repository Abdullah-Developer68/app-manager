# The folders everything else looks in.
.include "macros.inc"

.section .bss
.balign 8
.globl home, config, cache, data, state, data_dirs, bin_dirs, own_cache, locale, dpkg_dir
home: .skip 16
config: .skip 16
cache: .skip 16
data: .skip 16
state: .skip 16
own_cache: .skip 16
locale: .skip 16
dpkg_dir: .skip 16
data_dirs: .skip VEC_SIZE           # folders holding `applications` and `icons`, most important first
bin_dirs: .skip VEC_SIZE            # folders programs are started from

.section .rodata
n_home: .asciz "HOME"
n_config: .asciz "XDG_CONFIG_HOME"
n_cache: .asciz "XDG_CACHE_HOME"
n_data: .asciz "XDG_DATA_HOME"
n_state: .asciz "XDG_STATE_HOME"
n_dirs: .asciz "XDG_DATA_DIRS"
n_path: .asciz "PATH"
n_all: .asciz "LC_ALL"
n_messages: .asciz "LC_MESSAGES"
n_lang: .asciz "LANG"

# rdi: variable, rsi, rdx: folder in the home folder if it is not set, rcx: where to put it
fn env_folder
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    call getenv
    test rax, rax
    jz 1f
    test rdx, rdx
    jz 1f
    cmp byte ptr [rax], '/'
    je 2f
1:  inv join, [home], [home+8], r12, r13
2:  mov [r14], rax
    mov [r14+8], rdx
    done

# rdi: list of folders, rsi, rdx: one more, without what does not belong in a path (`/usr//share/`), if it is a full one
fn add_folder
    mov rbx, rdi
    mov r12, rsi
    lea r13, [rsi+rdx]
    test rdx, rdx
    jz 9f
    cmp byte ptr [r12], '/'
    jne 9f
    call sb_begin
1:  cmp r12, r13
    jae 5f
    cmp byte ptr [r12], '/'
    jne 2f
    inc r12
    jmp 1b
2:  mov r14, r12
3:  cmp r12, r13
    jae 4f
    cmp byte ptr [r12], '/'
    je 4f
    inc r12
    jmp 3b
4:  mov rdx, r12
    sub rdx, r14
    cmp rdx, 1
    jne 41f
    cmp byte ptr [r14], '.'
    je 1b
41: push rdx
    push rdx
    mov dil, '/'
    call sb_char
    pop rsi
    pop rsi
    mov rdi, r14
    call sb_str
    jmp 1b
5:  call sb_end
    test rdx, rdx
    jz 9f
    inv vec_add_new, rbx, rax
9:  done

fn env_init, 4
    lit rax, rdx, "/var/lib/dpkg"
    ststr dpkg_dir, rax, rdx
    mov edi, offset n_home
    call getenv
    test rax, rax
    jz 1f
    cmp byte ptr [rax], '/'
    je 2f
1:  lit rax, rdx, "/nonexistent"
2:  ststr home, rax, rdx
    lit rsi, rdx, ".config"
    inv env_folder, "offset n_config", , , "offset config"
    lit rsi, rdx, ".cache"
    inv env_folder, "offset n_cache", , , "offset cache"
    lit rsi, rdx, ".local/share"
    inv env_folder, "offset n_data", , , "offset data"
    lit rsi, rdx, ".local/state"
    inv env_folder, "offset n_state", , , "offset state"
    lit rdx, rcx, "app-manager-asm"
    inv join, [cache], [cache+8]
    ststr own_cache, rax, rdx

    mov edi, offset data_dirs
    mov esi, 16
    call vec_init
    inv add_folder, "offset data_dirs", [data], [data+8]
    mov edi, offset n_dirs
    call getenv
    inv add_listed, "offset data_dirs", rax, rdx
    # The well-known folders are added in case the app was started without the session's variables.
    lit rdx, rcx, "flatpak/exports/share"
    inv join, [data], [data+8]
    mov rsi, rax
    inv add_folder, "offset data_dirs"
    lit rsi, rdx, "/var/lib/flatpak/exports/share"
    inv add_folder, "offset data_dirs"
    lit rsi, rdx, "/usr/local/share"
    inv add_folder, "offset data_dirs"
    lit rsi, rdx, "/usr/share"
    inv add_folder, "offset data_dirs"
    lit rsi, rdx, "/var/lib/snapd/desktop"
    inv add_folder, "offset data_dirs"

    mov edi, offset bin_dirs
    mov esi, 16
    call vec_init
    lit rdx, rcx, ".local/bin"
    inv join, [home], [home+8]
    mov rsi, rax
    inv add_folder, "offset bin_dirs"
    lit rsi, rdx, "/usr/local/bin"
    inv add_folder, "offset bin_dirs"
    lit rsi, rdx, "/usr/bin"
    inv add_folder, "offset bin_dirs"
    lit rsi, rdx, "/bin"
    inv add_folder, "offset bin_dirs"
    lit rsi, rdx, "/snap/bin"
    inv add_folder, "offset bin_dirs"
    mov edi, offset n_path
    call getenv
    inv add_listed, "offset bin_dirs", rax, rdx

    mov edi, offset n_all
    call getenv
    test rdx, rdx
    jnz 3f
    mov edi, offset n_messages
    call getenv
    test rdx, rdx
    jnz 3f
    mov edi, offset n_lang
    call getenv
3:  ststr locale, rax, rdx
    call flatpak_root
    done

# rdi: list of folders, rsi, rdx: more of them with `:` between
fn add_listed, 4
    mov rbx, rdi
    test rsi, rsi
    jz 9f
    lea rdi, [rbp+v3]
    call cursor_init
1:  lea rdi, [rbp+v3]
    mov dl, ':'
    call next_part
    jno 9f
    inv add_folder, rbx, rax
    jmp 1b
9:  done

# rdi, rsi: path: adds it to the text begun, with the home folder written as `~`
fn sb_tilde
    mov r12, rdi
    mov r13, rsi
    inv path_under, r12, r13, [home], [home+8]
    jno 1f
    cmp r13, [home+8]
    jne 2f
    say_ "~/"
    done
2:  mov dil, '~'
    call sb_char
    mov rdi, r12
    add rdi, [home+8]
    mov rsi, r13
    sub rsi, [home+8]
    call sb_str
    done
1:  inv sb_str, r12, r13
    done
