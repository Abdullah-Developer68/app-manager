#!/bin/sh
# Assembles and links everything into ../build. Needs only `as` and `ld` (package binutils).
set -e
cd "$(dirname "$0")/src"
out="${OUT:-../build}"
mkdir -p "$out"
for file in *.s; do
    object="$out/${file%.s}.o"
    if [ "$file" -nt "$object" ] || [ -n "$(find . -name '*.inc' -newer "$object" 2>/dev/null)" ] || [ ! -e "$object" ]; then
        as --64 -mnaked-reg "$file" -o "$object" &
    fi
done
wait
link() { ld -static --gc-sections -z noexecstack -e "$1" -o "$out/$2" "$out"/*.o; }
link _start app-manager-asm
link helper_start app-manager-asm-helper
