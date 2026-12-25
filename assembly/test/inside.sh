# Runs inside of the sandbox that run.sh makes.
bad=0
# expect WHAT WANTED GOT
expect() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "WRONG $1: expected [$2], got [$3]"; bad=1; fi; }
has() { case "$3" in *"$2"*) echo "ok    $1";; *) echo "WRONG $1: [$2] is not in [$3]"; bad=1;; esac; }
installed() { dpkg-query -W -f '${Package}=${Version} ' 'zz-*' 2>/dev/null; }

dpkg -i /run/box/old/*.deb >/tmp/dpkg.log 2>&1 || { cat /tmp/dpkg.log; exit 1; }
A=app-manager-asm
expect "the package installs" "ii " "$(dpkg-query -W -f '${db:Status-Abbrev}' $A)"
has "its version" "$(dpkg-query -W -f '${Version}' $A)" "$($A --version)"

list=$($A --dump)
for name in zz-paint zz-needs zz-lib; do has "$name is listed" "app=deb:$name" "$list"; done
expect "it does not offer to delete itself" 1 "$(echo "$list" | sed -n '/^app=deb:app-manager-asm/,/^app=/p' | grep -c '^locked=.')"

mkdir -p ~/.config/zz-paint ~/.cache/zz-paint ~/.config/other; echo x >~/.config/zz-paint/settings; echo x >~/.cache/zz-paint/cache; echo x >~/.config/other/settings
plan=$($A --plan deb:zz-paint)
has "the plan names the package" "remove=zz-paint" "$plan"
has "and its settings" "data=1 $HOME/.config/zz-paint" "$plan"
has "what needs a package goes along" "remove=zz-needs" "$($A --plan deb:zz-lib)"

own=~/.local/share/applications/zz-paint.desktop
$A --test scale deb:zz-paint 100 app >/tmp/o 2>&1
has "a scale leads the command" "app-manager-asm/app-manager/scaled" "$(cat $own 2>&1)"
has "and is read again" "percent=100" "$($A --dump | sed -n '/^app=deb:zz-paint/,/^locked/p')"
expect "without a desktop the program still starts" "zz-paint 1.0" "$(sh -c "$(sed -n 's/^Exec=//p' $own | sed 's/ %U//')" 2>/dev/null)"
$A --test scale deb:zz-paint 0 app >/tmp/o 2>&1
expect "without a scale of its own the copy goes" no "$([ -e $own ] && echo yes || echo no)"

touch ~/deny; $A --test remove deb:zz-paint data >/tmp/o 2>&1
expect "nothing happens without the password" "zz-lib=1.0 zz-needs=1.0 zz-paint=1.0 " "$(installed)"
expect "nor to the data" x "$(cat ~/.config/zz-paint/settings)"; rm ~/deny
expect "the helper refuses what was not agreed to" "zz-lib=1.0 zz-needs=1.0 zz-paint=1.0 " \
    "$(/usr/libexec/app-manager-asm-helper delete remove zz-lib --expect zz-lib >/tmp/o 2>&1; installed)"

/usr/libexec/app-manager-asm-helper refresh >/tmp/o 2>&1
has "a new version is found" "zz-paint" "$($A --test check 2>&1)"
$A --test update deb:zz-paint >/tmp/o 2>&1
expect "one application is updated" "zz-lib=1.0 zz-needs=1.0 zz-paint=2.0 " "$(installed)"
$A --test check >/tmp/o 2>&1; $A --test update everything >/tmp/o 2>&1   # (it only takes what it has seen)
expect "everything is updated" "zz-lib=2.0 zz-needs=1.0 zz-paint=2.0 " "$(installed)"

$A --test remove deb:zz-paint data >/tmp/o 2>&1
expect "an application is deleted" "zz-lib=2.0 zz-needs=1.0 " "$(installed)"
expect "its data is gone, other data is not" "other" "$(ls ~/.config | grep -v app-manager | tr -d '\n')"
expect "the data is in the Trash" 2 "$(find ~/.local/share/Trash/files -mindepth 1 -maxdepth 1 | wc -l)"
$A --test remove deb:zz-lib >/tmp/o 2>&1
expect "and one that another needs, with that" "" "$(installed)"

dpkg -r $A >/tmp/dpkg.log 2>&1
expect "the package can be removed" "" "$(find /usr/bin /usr/libexec /usr/share/polkit-1/actions /usr/share/applications -name 'app-manager*' | tr '\n' ' ')"
exit $bad
