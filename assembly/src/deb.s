# Debian packages: read straight from dpkg's own files, so a full listing takes milliseconds.
.include "macros.inc"

.section .bss
.balign 8
.globl packages, package_map
packages: .skip VEC_SIZE            # of places of packages
package_map: .skip 8                # by name
providers: .skip 8                  # package or virtual name to the packages that satisfy it
wanted_by: .skip 8                  # name to the packages that cannot do without it
loaded: .skip 8

# Packages the desktop is made of. Losing one leaves Zorin OS unable to start, connect, update or be configured.
strs system_packages, "zorin-os-desktop", "zorin-os-minimal", "zorin-os-standard", "zorin-appearance", "zorin-os-upgrader", "ubuntu-desktop", "ubuntu-desktop-minimal", "ubuntu-minimal", "ubuntu-standard", "gnome-shell", "gnome-session-bin", "gnome-session", "gdm3", "mutter", "gnome-control-center", "gnome-settings-daemon", "nautilus", "xdg-desktop-portal", "xdg-desktop-portal-gnome", "network-manager", "systemd", "systemd-sysv", "dbus", "polkitd", "pkexec", "apt", "dpkg", "sudo", "snapd", "flatpak", "xwayland", "xorg", "xserver-xorg-core", "pipewire", "wireplumber", "grub-efi-amd64-signed", "grub-pc", "shim-signed", "linux-generic", "linux-image-generic", "app-manager", "app-manager-asm"

# rdi, rsi: package, rdx: what is known about it or 0 → yes if a removal that takes it along must not happen
fn system_reason
    mov r12, rdi
    mov r13, rsi
    mov rbx, rdx
    inv in_table, r12, r13, "offset system_packages"
    jyes 9f
    if_starts r12, r13, "linux-image-", 9f
    test rbx, rbx
    jz 8f
    cmp qword ptr [rbx+PKG_ESSENTIAL], 0
    jne 9f
    if_is [rbx+PKG_PRIORITY], [rbx+PKG_PRIORITY+8], "required", 9f
    if_is [rbx+PKG_PRIORITY], [rbx+PKG_PRIORITY+8], "important", 9f
8:  no
9:  yes

# rdi, rsi: `name (>= 1) [amd64]` → rax, rdx: the name
leaf relation_name
    call trim
    mov rcx, rdx
    xor edx, edx
1:  cmp rdx, rcx
    jae 2f
    movzx r8d, byte ptr [rax+rdx]
    cmp r8b, 32
    je 2f
    cmp r8b, '('
    je 2f
    cmp r8b, ':'
    je 2f
    cmp r8b, '['
    je 2f
    inc rdx
    jmp 1b
2:  ret

# rdi: list, rsi, rdx: value of a `Depends` or `Provides` line, rcx: 1 for those entries only that have no alternatives.
# Adds the names in it.
fn add_relations, 8
    mov rbx, rdi
    mov r15, rcx
    lea rdi, [rbp+v3]
    call cursor_init
1:  lea rdi, [rbp+v3]
    mov dl, ','
    call next_part
    jno 9f
    lea rdi, [rbp+v7]
    inv cursor_init, , rax
    xor r14d, r14d                  # names in this entry
2:  lea rdi, [rbp+v7]
    mov dl, '|'
    call next_part
    jno 4f
    inv relation_name, rax, rdx
    test rdx, rdx
    jz 2b
    inc r14
    mov r12, rax
    mov r13, rdx
    test r15, r15
    jnz 2b
    inv vec_push_str, rbx, r12, r13
    jmp 2b
4:  cmp r14, 1
    jne 1b
    test r15, r15
    jz 1b
    inv vec_push_str, rbx, r12, r13
    jmp 1b
9:  done

# rdi, rsi: one paragraph of dpkg's list → rax: the package, or 0 if it is not about an installed one
fn parse_package, 8
    .set k_in, v0
    lea rax, [rbp+v3]
    mov rdx, rsi
    mov rsi, rdi
    mov rdi, rax
    call cursor_init
    mov edi, PKG_BYTES
    call alloc
    mov rbx, rax
    mov qword ptr [rbx+PKG_PROVIDES+VEC_EACH], 16
    mov qword ptr [rbx+PKG_NEEDS+VEC_EACH], 16
    mov qword ptr [rbp+k_in], 0
1:  lea rdi, [rbp+v3]
    call next_line
    jno 8f
    test rdx, rdx
    jz 1b
    cmp byte ptr [rax], 32
    je 1b
    cmp byte ptr [rax], 9
    je 1b
    mov r12, rax
    mov r13, rdx
    inv find_byte, r12, r13, ':'
    cmp rax, -1
    je 1b
    mov r14, r12                    # the key is r14, rcx
    mov r15, rax
    lea rdi, [r12+rax+1]
    mov rsi, r13
    sub rsi, rax
    dec rsi
    call trim
    mov r12, rax
    mov r13, rdx
    # (looks at the first letter first: most lines are none of these)
    movzx eax, byte ptr [r14]
    cmp al, 'P'
    je 20f
    cmp al, 'S'
    je 30f
    cmp al, 'V'
    je 40f
    cmp al, 'A'
    je 41f
    cmp al, 'E'
    je 42f
    cmp al, 'I'
    je 43f
    cmp al, 'D'
    je 44f
    cmp al, 'C'
    je 46f
    jmp 1b
20: if_is r14, r15, "Package", 21f
    if_is r14, r15, "Priority", 22f
    if_is r14, r15, "Provides", 23f
    if_is r14, r15, "Pre-Depends", 45f
    if_is r14, r15, "Protected", 47f
    jmp 1b
21: ststr rbx+PKG_NAME, r12, r13
    jmp 1b
22: ststr rbx+PKG_PRIORITY, r12, r13
    jmp 1b
23: lea rdi, [rbx+PKG_PROVIDES]
    inv add_relations, , r12, r13, 0
    jmp 1b
30: if_is r14, r15, "Status", 31f
    if_is r14, r15, "Section", 32f
    jmp 1b
31: lit rdx, rcx, " installed"
    inv str_ends, r12, r13
    mov [rbp+k_in], rax
    jmp 1b
32: inv path_name, r12, r13
    ststr rbx+PKG_SECTION, rax, rdx
    jmp 1b
40: if_is r14, r15, "Version", 401f
    jmp 1b
401: ststr rbx+PKG_VERSION, r12, r13
    jmp 1b
41: if_is r14, r15, "Architecture", 411f
    jmp 1b
411: ststr rbx+PKG_ARCH, r12, r13
    jmp 1b
42: if_is r14, r15, "Essential", 47f
    jmp 1b
47: if_is r12, r13, "yes", 48f
    jmp 1b
48: mov qword ptr [rbx+PKG_ESSENTIAL], 1
    jmp 1b
43: if_is r14, r15, "Installed-Size", 431f
    jmp 1b
431: inv parse_num, r12, r13
    shl rax, 10
    mov [rbx+PKG_SIZE], rax
    jmp 1b
44: if_is r14, r15, "Depends", 45f
    if_is r14, r15, "Description", 441f
    jmp 1b
441: ststr rbx+PKG_SUMMARY, r12, r13
    jmp 1b
45: lea rdi, [rbx+PKG_NEEDS]
    inv add_relations, , r12, r13, 1
    jmp 1b
46: if_is r14, r15, "Conffiles", 461f
    jmp 1b
461: mov qword ptr [rbx+PKG_CONFFILES], 1
    jmp 1b
8:  cmp qword ptr [rbp+k_in], 0
    je 9f
    cmp qword ptr [rbx+PKG_NAME+8], 0
    je 9f
    mov rax, rbx
    test rax, rax
    done
9:  no

# Reads dpkg's list of packages, once → no if there is none
fn deb_load, 4
    cmp qword ptr [loaded], 0
    jne 8f
    mov edi, offset packages
    mov esi, 8
    call vec_init
    mov edi, 4000
    call map_new
    mov [package_map], rax
    mov qword ptr [loaded], 1
    lit rdx, rcx, "status"
    inv join, [dpkg_dir], [dpkg_dir+8]
    inv read_file, rax, rdx
    test rax, rax
    jz 9f
    lea rdi, [rbp+v3]
    mov rsi, rax
    call cursor_init
1:  lea rdi, [rbp+v3]
    call next_block
    jno 8f
    inv parse_package, rax, rdx
    jno 1b
    mov rbx, rax
    inv map_put, [package_map], [rbx], [rbx+8]
    test ecx, ecx
    jz 2f
    mov [rax], rbx
    inv vec_push_q, "offset packages", rbx
    jmp 1b
2:  # the same for another architecture: the first of the two wins, applications are not installed twice
    mov rax, [rax]
    ldstr rcx, rdx, rbx+PKG_ARCH
    ststr rax+PKG_MORE, rcx, rdx
    jmp 1b
8:  yes
9:  mov qword ptr [loaded], 0
    fail_ "dpkg's list of packages could not be read"

# → forgets what was read, after something changed
leaf deb_forget
    mov qword ptr [loaded], 0
    mov qword ptr [providers], 0
    ret

# rdi, rsi: name → rax: the package, or 0
leaf package_get
    mov rdx, rsi
    mov rsi, rdi
    mov rdi, [package_map]
    test rdi, rdi
    jz 1f
    sub rsp, 8
    call map_get
    lea rsp, [rsp+8]
    jz 1f
    mov rax, [rax]
    test rax, rax
    ret
1:  xor eax, eax
    ret

# How packages hang together.
fn deb_link
    cmp qword ptr [providers], 0
    jne 9f
    mov edi, 6000
    call map_new
    mov [providers], rax
    mov edi, 4000
    call map_new
    mov [wanted_by], rax
    mov rbx, [packages+VEC_AT]
    mov r12, [packages+VEC_LEN]
1:  test r12, r12
    jz 9f
    mov r13, [rbx]
    inv note_link, [providers], [r13], [r13+8], r13
    mov r14, [r13+PKG_PROVIDES+VEC_AT]
    mov r15, [r13+PKG_PROVIDES+VEC_LEN]
2:  test r15, r15
    jz 3f
    inv note_link, [providers], [r14], [r14+8], r13
    add r14, 16
    dec r15
    jmp 2b
3:  mov r14, [r13+PKG_NEEDS+VEC_AT]
    mov r15, [r13+PKG_NEEDS+VEC_LEN]
4:  test r15, r15
    jz 5f
    inv note_link, [wanted_by], [r14], [r14+8], r13
    add r14, 16
    dec r15
    jmp 4b
5:  add rbx, 8
    dec r12
    jmp 1b
9:  done
# rdi: map, rsi, rdx: name, rcx: one more package for it
fn note_link
    mov rbx, rcx
    call map_put
    mov r12, rax
    test ecx, ecx
    jz 1f
    mov edi, 8
    call vec_new
    mov [r12], rax
1:  inv vec_push_q, [r12], rbx
    done

# rdi, rsi: a package → rax: sorted list of what cannot stay when it goes, itself included. A quick look at dpkg's own list, for marking
# the packages the desktop needs. A dependency with alternatives is left out, because apt may install another one instead; `simulate` has
# the last word.
fn removal_closure, 8
    .set c_gone, v0                 # names
    .set c_queue, v1                # packages
    .set c_p, v2
    mov r12, rdi
    mov r13, rsi
    call deb_link
    mov edi, 16
    call vec_new
    mov [rbp+c_gone], rax
    inv vec_push_str, rax, r12, r13
    mov edi, 8
    call vec_new
    mov [rbp+c_queue], rax
    inv package_get, r12, r13
    jz 8f
    mov qword ptr [rax+PKG_GONE], 1
    inv vec_push_q, [rbp+c_queue], rax
1:  mov rcx, [rbp+c_queue]
    mov rax, [rcx+VEC_LEN]
    test rax, rax
    jz 7f
    dec rax
    mov [rcx+VEC_LEN], rax
    mov rcx, [rcx+VEC_AT]
    mov rbx, [rcx+rax*8]
    mov [rbp+c_p], rbx
    # everything that wants its name, or one of those it provides
    inv closure_step, [rbx], [rbx+8], [rbp+c_gone], [rbp+c_queue]
    mov r14, [rbx+PKG_PROVIDES+VEC_AT]
    mov r15, [rbx+PKG_PROVIDES+VEC_LEN]
2:  test r15, r15
    jz 1b
    inv closure_step, [r14], [r14+8], [rbp+c_gone], [rbp+c_queue]
    add r14, 16
    dec r15
    jmp 2b
7:  # takes the marks away again
    mov rax, [rbp+c_gone]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
71: test r12, r12
    jz 8f
    inv package_get, [rbx], [rbx+8]
    jz 72f
    mov qword ptr [rax+PKG_GONE], 0
72: add rbx, 16
    dec r12
    jmp 71b
8:  inv vec_sort_strs, [rbp+c_gone]
    mov rax, [rbp+c_gone]
    done
# rdi, rsi: a name that is not there any more, rdx: list of names, rcx: queue. Adds those that wanted it and now lack something.
fn closure_step, 2
    mov [rbp+v0], rdx
    mov [rbp+v1], rcx
    mov rdx, rsi
    mov rsi, rdi
    inv map_get, [wanted_by]
    jz 9f
    mov rax, [rax]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
1:  test r12, r12
    jz 9f
    mov r13, [rbx]
    cmp qword ptr [r13+PKG_GONE], 0
    jne 5f
    mov r14, [r13+PKG_NEEDS+VEC_AT]
    mov r15, [r13+PKG_NEEDS+VEC_LEN]
2:  test r15, r15
    jz 5f
    inv lost, [r14], [r14+8]
    jyes 3f
    add r14, 16
    dec r15
    jmp 2b
3:  mov qword ptr [r13+PKG_GONE], 1
    inv vec_push_str, [rbp+v0], [r13], [r13+8]
    inv vec_push_q, [rbp+v1], r13
5:  add rbx, 8
    dec r12
    jmp 1b
9:  done
# rdi, rsi: a name → yes if all that satisfied it is gone (a dependency that was not satisfied to begin with says nothing)
leaf lost
    mov rdx, rsi
    mov rsi, rdi
    mov rdi, [providers]
    sub rsp, 8
    call map_get
    lea rsp, [rsp+8]
    jz 3f
    mov rax, [rax]
    mov rcx, [rax+VEC_AT]
    mov rdx, [rax+VEC_LEN]
1:  test rdx, rdx
    jz 2f
    mov rax, [rcx]
    cmp qword ptr [rax+PKG_GONE], 0
    je 3f
    add rcx, 8
    dec rdx
    jmp 1b
2:  mov eax, 1
    test eax, eax
    ret
3:  xor eax, eax
    ret

# rdi, rsi: the package to remove, rdx: list of those that would go → rax, rdx: why that must be refused, or 0
fn refusal, 2
    mov r12, rdi
    mov r13, rsi
    mov rbx, [rdx+VEC_AT]
    mov r14, [rdx+VEC_LEN]
    xor r15d, r15d
    call sb_begin
    say_ "Removing it would also remove "
1:  test r14, r14
    jz 5f
    inv package_get, [rbx], [rbx+8]
    inv system_reason, [rbx], [rbx+8], rax
    jno 4f
    inv str_eq, [rbx], [rbx+8], r12, r13
    jyes 7f
    test r15, r15
    jz 2f
    say_ ", "
2:  inc r15
    inv sb_str, [rbx], [rbx+8]
4:  add rbx, 16
    dec r14
    jmp 1b
5:  test r15, r15
    jz 6f
    say_ ", which Zorin OS needs."
    call sb_end
    test rax, rax
    done
6:  call sb_peek
    no
7:  call sb_peek
    lit rax, rdx, "Part of the system. Zorin OS needs it to work."
    test rax, rax
    done

# rdi, rsi: package, rdx, rcx: `list`, `postrm`… → rax, rdx: dpkg's file of that kind, or 0
fn info_file, 2
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    xor ebx, ebx
1:  call sb_begin
    inv sb_str, [dpkg_dir], [dpkg_dir+8]
    say_ "/info/"
    inv sb_str, r12, r13
    test ebx, ebx
    jz 2f
    say_ ":amd64"
2:  mov dil, '.'
    call sb_char
    inv sb_str, r14, r15
    call sb_end
    mov [rbp+v0], rax
    mov [rbp+v1], rdx
    inv exists, rax, rdx
    jyes 3f
    inc ebx
    cmp ebx, 2
    jb 1b
    no
3:  mov rax, [rbp+v0]
    mov rdx, [rbp+v1]
    test rax, rax
    done
# rdi, rsi: package → rax: when it was installed or last updated, or -1
leaf deb_changed
    lit rdx, rcx, "list"
    sub rsp, 8
    call info_file
    lea rsp, [rsp+8]
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    jmp mtime
1:  mov rax, -1
    ret
# rdi, rsi: package → rax, rdx: everything it put on disk, a line each (rdx 0 when nothing is known)
leaf deb_files
    lit rdx, rcx, "list"
    sub rsp, 8
    call info_file
    lea rsp, [rsp+8]
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    jmp read_file
1:  xor edx, edx
    ret
# rdi, rsi: package → rax: bytes its files take, for one that does not say how large it is
fn deb_measure, 24
    call deb_files
    lea rdi, [rbp+v3]
    inv cursor_init, , rax
    xor ebx, ebx
1:  lea rdi, [rbp+v3]
    call next_line
    jno 9f
    lea rcx, [rbp+v23]
    inv lstat_path, rax, rdx, rcx
    jno 1b
    mov eax, [rbp+v23+24]
    and eax, 0170000
    cmp eax, 0040000
    je 1b
    add rbx, [rbp+v23+48]
    jmp 1b
9:  mov rax, rbx
    done
# rdi, rsi: package → yes if purging it deletes more than removing it: settings in `/etc`, or what its own clean-up script takes along
fn purge_takes_more
    mov r12, rdi
    mov r13, rsi
    inv package_get, r12, r13
    jz 1f
    cmp qword ptr [rax+PKG_CONFFILES], 0
    jne 9f
1:  lit rdx, rcx, "postrm"
    inv info_file, r12, r13
    jz 8f
    inv read_file, rax, rdx
    test rax, rax
    jz 8f
    mov r12, rax
    mov r13, rdx
    if_has r12, r13, "purge", 9f
8:  no
9:  yes

# The names of the packages Zorin OS came with, a line each. → rax, rdx, or 0
.section .rodata
first_record: .asciz "/var/log/installer/initial-status.gz"
.set FIRST_LEN, . - first_record - 1
fn first_installation, 8
    call state_begin
    inv state_file, "offset first_record", FIRST_LEN
    call sb_end
    mov r12, rax
    mov r13, rdx
    lit rdi, rsi, "first-installation"
    inv kept_read, , , r12, r13
    jnz 9f
    call argv_begin
    arg_lit "zcat"
    arg_lit "/var/log/installer/initial-status.gz"
    call argv_end
    inv proc_run, rax, 0
    cmp qword ptr [rax+PROC_STATUS], 0
    jne 8f
    lea rdi, [rbp+v3]
    inv cursor_init, , [rax+PROC_OUT], [rax+PROC_OUT+8]
    call sb_begin
1:  lea rdi, [rbp+v3]
    call next_line
    jno 3f
    mov rbx, rax
    mov r14, rdx
    if_starts rbx, r14, "Package: ", 2f
    jmp 1b
2:  lea rdi, [rbx+9]
    lea rsi, [r14-9]
    call sb_str
    mov dil, 10
    call sb_char
    jmp 1b
3:  call sb_end
    mov rbx, rax
    mov r14, rdx
    lit rdi, rsi, "first-installation"
    inv kept_write, , , r12, r13, rbx, r14
    mov rax, rbx
    mov rdx, r14
    test rax, rax
9:  done
8:  no

# → rax: map holding the packages that came along with another, by `name:architecture`; 0 if apt's notes cannot be read
fn automatic, 12
    call sb_begin
    inv path_parent, [dpkg_dir], [dpkg_dir+8]
    inv sb_str, rax, rdx
    say_ "/apt/extended_states"
    call sb_end
    inv read_file, rax, rdx
    test rax, rax
    jz 9f
    lea rdi, [rbp+v3]
    inv cursor_init, , rax
    mov edi, 2000
    call map_new
    mov rbx, rax
1:  lea rdi, [rbp+v3]
    call next_block
    jno 8f
    lea rdi, [rbp+v7]
    inv cursor_init, , rax
    xor r14d, r14d                  # package
    xor r15d, r15d
    mov qword ptr [rbp+v8], 0       # architecture
    mov qword ptr [rbp+v9], 0
    mov qword ptr [rbp+v10], 0      # auto
2:  lea rdi, [rbp+v7]
    call next_line
    jno 6f
    mov r12, rax
    mov r13, rdx
    if_starts r12, r13, "Package:", 3f
    if_starts r12, r13, "Architecture:", 4f
    if_starts r12, r13, "Auto-Installed:", 5f
    jmp 2b
3:  lea rdi, [r12+8]
    lea rsi, [r13-8]
    call trim
    mov r14, rax
    mov r15, rdx
    jmp 2b
4:  lea rdi, [r12+13]
    lea rsi, [r13-13]
    call trim
    mov [rbp+v8], rax
    mov [rbp+v9], rdx
    jmp 2b
5:  lea rdi, [r12+15]
    lea rsi, [r13-15]
    call trim
    inv parse_num, rax, rdx
    mov [rbp+v10], rax
    jmp 2b
6:  cmp qword ptr [rbp+v10], 0
    je 1b
    inv with_architecture, r14, r15, [rbp+v8], [rbp+v9]
    mov rsi, rax
    inv map_put, rbx
    jmp 1b
8:  mov rax, rbx
    test rax, rax
    done
9:  no
# rdi, rsi: package, rdx, rcx: architecture → rax, rdx: both; one for every architecture (`all`) counts under dpkg's own
fn with_architecture
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    test r15, r15
    jz 1f
    if_is r14, r15, "all", 1f
    if_is r14, r15, "any", 1f
    jmp 2f
1:  lit rdi, rsi, "dpkg"
    call package_get
    jz 2f
    ldstr r14, r15, rax+PKG_ARCH
2:  call sb_begin
    inv sb_str, r12, r13
    mov dil, ':'
    call sb_char
    inv sb_str, r14, r15
    call sb_end
    done

strs library_sections, "libs", "libdevel", "oldlibs", "metapackages"
strs program_folders, "/usr/bin/", "/usr/sbin/", "/bin/", "/sbin/", "/usr/local/bin/"

# → rax: list of the packages the user added themselves that put a program on the `PATH`: asked for, and not part of the first installation
fn user_commands, 8
    .set u_auto, v0
    .set u_first, v1
    .set u_list, v2
    mov edi, 16
    call vec_new
    mov [rbp+u_list], rax
    call automatic
    mov [rbp+u_auto], rax
    jz 9f
    # Without the installer's record there is no telling the user's packages from Zorin's own.
    call first_installation
    jz 9f
    lea rdi, [rbp+v5]
    inv cursor_init, , rax
    mov edi, 3000
    call map_new
    mov [rbp+u_first], rax
1:  lea rdi, [rbp+v5]
    call next_line
    jno 2f
    mov rsi, rax
    inv map_put, [rbp+u_first]
    jmp 1b
2:  mov rbx, [packages+VEC_AT]
    mov r12, [packages+VEC_LEN]
3:  test r12, r12
    jz 9f
    mov r13, [rbx]
    inv with_architecture, [r13], [r13+8], [r13+PKG_ARCH], [r13+PKG_ARCH+8]
    mov rsi, rax
    inv map_get, [rbp+u_auto]
    jz 4f
    cmp qword ptr [r13+PKG_MORE+8], 0
    je 7f
    inv with_architecture, [r13], [r13+8], [r13+PKG_MORE], [r13+PKG_MORE+8]
    mov rsi, rax
    inv map_get, [rbp+u_auto]
    jnz 7f
4:  inv map_get, [rbp+u_first], [r13], [r13+8]
    jnz 7f
    if_starts [r13], [r13+8], "linux-", 7f
    inv in_table, [r13+PKG_SECTION], [r13+PKG_SECTION+8], "offset library_sections"
    jyes 7f
    inv has_program, [r13], [r13+8]
    jno 7f
    inv vec_push_str, [rbp+u_list], [r13], [r13+8]
7:  add rbx, 8
    dec r12
    jmp 3b
9:  mov rax, [rbp+u_list]
    done
# rdi, rsi: package → yes if it has a file in a folder of programs
fn has_program, 4
    call deb_files
    lea rdi, [rbp+v3]
    inv cursor_init, , rax
1:  lea rdi, [rbp+v3]
    call next_line
    jno 9f
    mov r12, rax
    mov r13, rdx
    mov ebx, offset program_folders
2:  cmp qword ptr [rbx], 0
    je 1b
    inv str_starts, r12, r13, [rbx], [rbx+8]
    jyes 8f
    add rbx, 16
    jmp 2b
8:  yes
9:  no

# rdi, rsi → yes if dpkg would accept it as a name, so nothing else can reach a root command line
leaf valid_name
    cmp rsi, 2
    jb 8f
    xor ecx, ecx
1:  movzx eax, byte ptr [rdi+rcx]
    lea edx, [rax-'a']
    cmp edx, 26
    jb 2f
    lea edx, [rax-'0']
    cmp edx, 10
    jb 2f
    test rcx, rcx
    jz 8f
    cmp al, '+'
    je 2f
    cmp al, '-'
    je 2f
    cmp al, '.'
    jne 8f
2:  inc rcx
    cmp rcx, rsi
    jb 1b
    mov eax, 1
    test eax, eax
    ret
8:  xor eax, eax
    ret

# ---- who owns a file ----
# rdi: list of paths → rax: map from those a package owns to the place of a string with its name; 0 if dpkg's lists could not be read
fn owners, 14
    .set o_wanted, v0
    .set o_marks, v1
    .set o_found, v2
    .set o_paths, v3
    .set o_diverted, v4
    .set o_name, v6
    .set o_heap, v7
    mov [rbp+o_paths], rdi
    mov rdi, [rdi+VEC_LEN]
    call map_new
    mov [rbp+o_wanted], rax
    mov edi, 0x10000
    call alloc
    mov [rbp+o_marks], rax
    mov edi, 200
    call map_new
    mov [rbp+o_found], rax
    # The lists are some hundred thousand lines, nearly all about something else. The length and the end of a path tell most of them.
    mov rax, [rbp+o_paths]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
1:  test r12, r12
    jz 2f
    mov r13, [rbx]
    mov r14, [rbx+8]
    add rbx, 16
    dec r12
    cmp r14, 4
    jb 1b
    inv map_put, [rbp+o_wanted], r13, r14
    lea rcx, [rbx-16]
    mov [rax], rcx
    mov eax, [r13+r14-4]
    xor eax, r14d
    imul eax, eax, 0x9E3779B1
    shr eax, 16
    mov rcx, [rbp+o_marks]
    mov byte ptr [rcx+rax], 1
    jmp 1b
2:  call diversions
    mov [rbp+o_diverted], rax
    lit rdx, rcx, "info"
    inv join, [dpkg_dir], [dpkg_dir+8]
    mov r12, rax
    mov r13, rdx
    inv read_dir, r12, r13
    mov rbx, rax
    cmp qword ptr [rbx+VEC_LEN], 0
    je 9f
    inv sort, [rbx+VEC_AT], [rbx+VEC_LEN], 24, "offset cmp_strs"
    mov r14, [rbx+VEC_AT]
    mov r15, [rbx+VEC_LEN]
3:  test r15, r15
    jz 8f
    if_ends [r14], [r14+8], ".list", 4f
    jmp 7f
4:  # the package is what is before `:` or `.list`; only installed ones count
    mov rsi, [r14+8]
    sub rsi, 5
    mov rbx, rsi
    inv find_byte, [r14], , ':'
    cmp rax, -1
    cmovne rbx, rax
    inv package_get, [r14], rbx
    jz 7f
    mov [rbp+o_name], rax
    mov rax, [heap_at]
    mov [rbp+o_heap], rax
    inv join, r12, r13, [r14], [r14+8]
    inv read_file, rax, rdx
    test rax, rax
    jz 7f
    inv owned_lines, rax, rdx, [rbp+o_marks], [rbp+o_wanted], [rbp+o_found], [rbp+o_name]
    test rax, rax
    jz 5f
    # (a file with nothing in it for us need not stay in memory)
    jmp 7f
5:  mov rdi, [rbp+o_heap]
    call heap_back
7:  add r14, 24
    dec r15
    jmp 3b
8:  # Two packages may list one file when the second has put its own in the place of the first one's. It is the second one's then.
    mov rax, [rbp+o_diverted]
    mov rbx, [rax+VEC_AT]
    mov r12, [rax+VEC_LEN]
81: test r12, r12
    jz 82f
    inv map_get, [rbp+o_found], [rbx], [rbx+8]
    jz 83f
    mov r13, rax
    cmp byte ptr [rbx+32], 0        # it lists the file itself
    je 83f
    lea rax, [rbx+16]
    mov [r13], rax
83: add rbx, 40
    dec r12
    jmp 81b
82: mov rax, [rbp+o_found]
    test rax, rax
    done
9:  no
# rdi: where the heap was: what was made since goes away
leaf heap_back
    mov rcx, [heap_at]
    mov [heap_at], rdi
    sub rcx, rdi
    xor eax, eax
    rep stosb
    ret

# rdi, rsi: lines, rdx: marks, rcx: wanted, r8: found, r9: package → rax: how many of them were wanted
fn owned_lines, 6
    mov [rbp+v0], rdx
    mov [rbp+v1], rcx
    mov [rbp+v2], r8
    mov [rbp+v3], r9
    mov qword ptr [rbp+v4], 0
    mov r12, rdi                    # start of the line
    mov rbx, rdi                    # looked at up to here, in steps of 16
    lea r13, [rdi+rsi]
    mov eax, 0x0a0a0a0a
    movd xmm2, eax
    pshufd xmm2, xmm2, 0
1:  cmp rbx, r13
    jae 9f
    movdqu xmm0, [rbx]
    pcmpeqb xmm0, xmm2
    pmovmskb r14d, xmm0
    test r14d, r14d
    jz 5f
2:  bsf ecx, r14d
    lea rdx, [rbx+rcx]              # end of the line
    cmp rdx, r13
    jae 9f
    lea eax, [r14-1]
    and r14d, eax
    mov rcx, rdx
    sub rcx, r12
    cmp rcx, 4
    jb 4f
    mov eax, [rdx-4]
    xor eax, ecx
    imul eax, eax, 0x9E3779B1
    shr eax, 16
    mov rsi, [rbp+v0]
    cmp byte ptr [rsi+rax], 0
    jne 6f
4:  lea r12, [rdx+1]
    test r14d, r14d
    jnz 2b
5:  add rbx, 16
    jmp 1b
6:  # looks alike
    mov r15, rdx
    inv map_get, [rbp+v1], r12, rcx
    jz 7f
    mov rcx, [rax]
    inc qword ptr [rbp+v4]
    inv map_put, [rbp+v2], [rcx], [rcx+8]
    test ecx, ecx
    jz 7f                           # the first package that lists it has it
    mov rcx, [rbp+v3]
    mov [rax], rcx
7:  mov rdx, r15
    mov eax, 0x0a0a0a0a
    movd xmm2, eax
    pshufd xmm2, xmm2, 0
    jmp 4b
9:  mov rax, [rbp+v4]
    done

# → rax: list of what dpkg diverted: path, package that put its own file there, and whether that package lists the path (40 bytes each)
fn diversions, 8
    mov edi, 40
    call vec_new
    mov rbx, rax
    lit rdx, rcx, "diversions"
    inv join, [dpkg_dir], [dpkg_dir+8]
    inv read_file, rax, rdx
    test rax, rax
    jz 9f
    lea rdi, [rbp+v3]
    inv cursor_init, , rax
1:  lea rdi, [rbp+v3]
    call next_line
    jno 9f
    mov r12, rax
    mov r13, rdx
    lea rdi, [rbp+v3]
    call next_line
    jno 9f
    lea rdi, [rbp+v3]
    call next_line
    jno 9f
    mov r14, rax
    mov r15, rdx
    inv vec_push, rbx
    ststr rax, r12, r13
    ststr rax+16, r14, r15
    mov [rbp+v0], rax
    inv package_get, r14, r15
    jz 1b
    inv lists_file, r14, r15, r12, r13
    mov rcx, [rbp+v0]
    mov [rcx+32], rax
    jmp 1b
9:  mov rax, rbx
    done
# rdi, rsi: package, rdx, rcx: path → yes if it is in the package's list
fn lists_file, 4
    mov r12, rdx
    mov r13, rcx
    call deb_files
    lea rdi, [rbp+v3]
    inv cursor_init, , rax
1:  lea rdi, [rbp+v3]
    call next_line
    jno 9f
    inv str_eq, rax, rdx, r12, r13
    jno 1b
    yes
9:  no

# ---- what apt itself says it would do. The user confirms this, and the root helper checks it again. ----
.section .bss
.balign 8
.globl sim_remove, sim_install
sim_remove: .skip 8                 # sorted lists of names
sim_install: .skip 8                # replacements apt would bring in: without GNOME Terminal, something else has to provide a terminal

# rdi, rsi: package, rdx: 1 to purge, rcx: 1 to ask without the catalogue → rax: apt at work on the question
fn ask_apt_begin
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    call argv_begin
    arg_lit "apt-get"
    arg_lit "-s"
    arg_lit "-o"
    arg_lit "Debug::NoLocking=1"
    test r15, r15
    jz 2f
    arg_lit "-o"
    arg_lit "Dir::State::lists=/dev/null/none"
    arg_lit "-o"
    arg_lit "Dir::Etc::sourcelist=/dev/null"
    arg_lit "-o"
    arg_lit "Dir::Etc::sourceparts=/dev/null"
    # (the prepared copies of it are not read, and those made here are not kept)
    arg_lit "-o"
    arg_lit "Dir::Cache::pkgcache="
    arg_lit "-o"
    arg_lit "Dir::Cache::srcpkgcache="
2:  test r14, r14
    jnz 3f
    arg_lit "remove"
    jmp 4f
3:  arg_lit "purge"
4:  arg_lit "--"
    arg_str r12, r13
    call argv_end
    inv proc_start, rax, P_CLANG
    done
# rdi: apt at work, rsi, rdx: the package → yes, and the two lists above; no with an `error`
fn ask_apt_end
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    inv proc_finish, rbx, -1
    cmp qword ptr [rbx+PROC_STATUS], 0
    je 5f
    call sb_begin
    say_ "apt could not work out this removal: "
    inv trim, [rbx+PROC_ERR], [rbx+PROC_ERR+8]
    inv sb_str, rax, rdx
    call sb_end
    ststr error, rax, rdx
    no
5:  inv parse_simulation, [rbx+PROC_OUT], [rbx+PROC_OUT+8]
    inv vec_has_str, [sim_remove], r12, r13
    jyes 6f
    fail_ "apt does not have this package installed"
6:  yes
# rdi, rsi: package, rdx: 1 to purge → the same, all at once
fn simulate
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    inv valid_name, r12, r13
    jyes 1f
    fail_ "That is not the name of a package"
1:  inv ask_apt_begin, r12, r13, r14, 0
    inv ask_apt_end, rax, r12, r13
    done
# rdi, rsi: what `apt-get -s` said
fn parse_simulation, 12
    mov rdx, rsi
    mov rsi, rdi
    lea rdi, [rbp+v3]
    call cursor_init
    mov edi, 16
    call vec_new
    mov [sim_remove], rax
    mov edi, 16
    call vec_new
    mov [sim_install], rax
1:  lea rdi, [rbp+v3]
    call next_line
    jno 8f
    lea rdi, [rbp+v7]
    inv cursor_init, , rax
    lea rdi, [rbp+v7]
    call next_word
    jno 1b
    mov r12, rax
    mov r13, rdx
    lea rdi, [rbp+v7]
    call next_word
    jno 1b
    mov r14, rax
    mov r15, rdx
    inv find_byte, r14, r15, ':'
    cmp rax, -1
    cmovne r15, rax
    mov rbx, [sim_remove]
    if_is r12, r13, "Remv", 2f
    if_is r12, r13, "Purg", 2f
    mov rbx, [sim_install]
    if_is r12, r13, "Inst", 2f
    jmp 1b
2:  inv vec_push_str, rbx, r14, r15
    jmp 1b
8:  inv vec_sort_strs, [sim_remove]
    inv vec_dedup_strs, [sim_remove]
    inv vec_sort_strs, [sim_install]
    inv vec_dedup_strs, [sim_install]
    done

# What removing the package takes along, usually said much sooner than `simulate` says it.
#
# Most of the time apt takes goes into the catalogue of everything that could be installed. It only matters when something else needs the
# package: then apt may bring in a replacement for it. So first apt is asked without the catalogue, and when nothing but the package
# itself would go, that is the answer.
# rdi, rsi: package → rax: apt at work, or 0
fn foresee_begin
    mov r12, rdi
    mov r13, rsi
    inv valid_name, r12, r13
    jno 1f
    inv ask_apt_begin, r12, r13, 0, 1
1:  done
# rdi: what foresee_begin gave, rsi, rdx: package → as ask_apt_end
fn foresee_end
    mov r12, rsi
    mov r13, rdx
    test rdi, rdi
    jz 1f
    inv ask_apt_end, , r12, r13
    jno 1f
    mov rax, [sim_install]
    cmp qword ptr [rax+VEC_LEN], 0
    jne 1f
    mov rax, [sim_remove]
    cmp qword ptr [rax+VEC_LEN], 1
    jne 1f
    yes
1:  inv simulate, r12, r13, 0
    done
