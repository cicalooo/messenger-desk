#!/usr/bin/env bash
# Self-check of the wrapper without a device: name sanitizing, display-id parsing,
# and the exact adb commands the hooks send (adb replaced by a logging stub).
set -euo pipefail
cd "$(dirname "$0")"
source ./messenger

fail=0
check() { [[ $2 == "$3" ]] || { printf 'FAIL %s\n  got:  %s\n  want: %s\n' "$1" "$2" "$3"; fail=1; }; }

check plain "$(safe_name /x/report.pdf)" report.pdf
check spaces "$(safe_name '/x/my file (1).png')" 'my_file__1_.png'
check shell-chars "$(safe_name '/x/a;rm -rf $HOME`x`.png')" 'a_rm_-rf__HOME_x_.png'
check dotfile "$(safe_name /x/.hidden)" _hidden
check dotdot "$(safe_name ..)" _.
check empty "$(safe_name /x/)" file
long=$(printf 'a%.0s' {1..250})
check long-keeps-ext "$(safe_name "/x/$long.pdf")" "$(printf 'a%.0s' {1..196}).pdf"

RUN=$(mktemp -d)
trap 'rm -rf "$RUN"' EXIT
printf '%s\n' 'INFO: scrcpy 5.1' '[server] INFO: New display: 1080x2340/420 (id=7)' | track_display >/dev/null
check display-id "$(cat "$RUN/display")" 7

# app-ids.txt: the shipped file, then comments/blanks/trailing comment, then bad lines
check app-ids-shipped "$(app_ids)" "com.facebook.orca
com.facebook.orca.hush"
APP_IDS=$RUN/app-ids.txt
printf '# header\n\n  com.example.one   # trailing\ncom.example.two' > "$APP_IDS"   # no final newline
check app-ids-parse "$(app_ids)" "com.example.one
com.example.two"
for bad in 'com.x;reboot' 'com.x com.y' 'nodots' '+com.x' 'com.x/.Main'; do
    printf '%s\n' "$bad" > "$APP_IDS"
    if (app_ids) >/dev/null 2>&1; then fail=1; echo "FAIL app id accepted: $bad"; fi
done
pm='package:com.android.chrome
package:com.facebook.orca.hush
package:com.facebook.orca.hushx'
check pick-installed "$(first_installed $'com.facebook.orca\ncom.facebook.orca.hush' "$pm")" com.facebook.orca.hush
check pick-preference "$(first_installed $'com.facebook.orca.hush\ncom.android.chrome' "$pm")" com.facebook.orca.hush
check pick-none "$(first_installed com.facebook.orca "$pm" || echo none)" none
printf '%s\n' com.facebook.orca.hush > "$RUN/app"

mkdir -p "$RUN/bin"
cat > "$RUN/bin/adb" <<'EOF'
#!/bin/sh
[ "$1 $2" = "mdns services" ] && exec cat "$MDNS_OUT"
printf '%s\n' "$*" >> "$ADB_LOG"
EOF
chmod +x "$RUN/bin/adb"
export PATH=$RUN/bin:$PATH ADB_LOG=$RUN/adb.log MDNS_OUT=$RUN/mdns

# mdns lookup for QR pairing (format of `adb mdns services`, tab-separated)
printf 'List of discovered mdns services\n%s\t%s\t%s\n%s\t%s\t%s\n%s\t%s\t%s\n' \
    adb-R5CX00000000-Ab1Cd2 _adb-tls-connect._tcp 192.0.2.128:39707 \
    messenger-desk-123 _adb-tls-pairing._tcp 192.0.2.128:41234 \
    adb-0123456789ABCDEF _adb._tcp 192.0.2.240:5555 > "$MDNS_OUT"
check mdns-pairing "$(mdns_find messenger-desk-123 _adb-tls-pairing)" 192.0.2.128:41234
check mdns-other-name "$(mdns_find messenger-desk-999 _adb-tls-pairing)" ""
check mdns-connect-by-ip "$(mdns_find '' _adb-tls-connect 192.0.2.128)" 192.0.2.128:39707
check mdns-ip-prefix "$(mdns_find '' _adb-tls-connect 192.0.2.12)" ""
check mdns-type-exact "$(mdns_find '' _adb 192.0.2.240)" 192.0.2.240:5555

# links: a new display registers the session with the companion
(LINK_PORT=4321 LINK_TOKEN=Tok3nTok3nTok3nX track_display <<<'[server] INFO: New display: 1x1/1 (id=7)' >/dev/null)
for _ in {1..20}; do rg -q 'method session' "$ADB_LOG" 2>/dev/null && break; sleep 0.1; done
check link-session "$(cat "$ADB_LOG")" \
    "shell content call --uri $CTL --method session --arg 7 --extra port:i:4321 --extra token:s:Tok3nTok3nTok3nX"
: > "$ADB_LOG"

# links: the listener opens only http(s) URLs sent with the token
printf '#!/bin/sh\nprintf "%%s\\n" "$1" >> "$OPEN_LOG"\n' > "$RUN/bin/xdg-open"
chmod +x "$RUN/bin/xdg-open"
export OPEN_LOG=$RUN/opened
token=AbCdEfGh0123456789
coproc LISTEN { LINK_TOKEN=$token exec python3 -I ./link-listener.py; }
read -r lport <&"${LISTEN[0]}"
send_link() {
    local reply=
    exec 3<>"/dev/tcp/127.0.0.1/$lport"
    printf '%s %s\n' "$1" "$2" >&3
    read -r -t 3 reply <&3 || true
    exec 3<&-
    printf '%s' "$reply"
}
check link-ok "$(send_link $token 'https://example.com/a?b=1&c=%20')" ok
check link-iri "$(send_link $token 'https://例え.jp/パス')" ok
check link-bad-token "$(send_link wrongwrongwrong0000 https://evil.example)" ""
check link-no-token "$(send_link https://evil.example '')" ""
check link-javascript "$(send_link $token 'javascript:alert(1)')" ""
check link-file "$(send_link $token file:///etc/passwd)" ""
check link-space "$(send_link $token 'https://a.example --new-window')" ""
check link-option "$(send_link $token '--help')" ""
for _ in {1..20}; do [[ $(wc -l < "$OPEN_LOG" 2>/dev/null) == 2 ]] && break; sleep 0.1; done
check link-opened "$(cat "$OPEN_LOG")" 'https://example.com/a?b=1&c=%20
https://例え.jp/パス'
kill "$LISTEN_PID"

# drop: names sanitized, same name twice de-duplicated, directories skipped
mkdir -p "$RUN/d1" "$RUN/d2" "$RUN/dir"
touch "$RUN/d1/My Report.pdf" "$RUN/d1/a.png" "$RUN/d2/a.png"
(hook_drop "$RUN/d1/My Report.pdf" "$RUN/d1/a.png" "$RUN/dir" "$RUN/d2/a.png") 2>/dev/null
check drop "$(cat "$ADB_LOG")" "push -q $RUN/d1/My Report.pdf $INBOX/My_Report.pdf
push -q $RUN/d1/a.png $INBOX/a.png
push -q $RUN/d2/a.png $INBOX/2-a.png
shell content call --uri $CTL --method stage --arg My_Report.pdf,a.png,2-a.png --extra target:s:com.facebook.orca.hush
shell am start --display 7 -n $PKG/.Share"

# drop: an explicit share activity must belong to the running app
: > "$ADB_LOG"
(SHARE_TARGET=com.facebook.orca.hush/com.facebook.Share hook_drop "$RUN/d1/a.png")
check share-target "$(tail -n 2 "$ADB_LOG" | head -n 1)" \
    "shell content call --uri $CTL --method stage --arg a.png --extra target:s:com.facebook.orca.hush/com.facebook.Share"
if (SHARE_TARGET=com.evil.app/.Steal hook_drop "$RUN/d1/a.png") 2>/dev/null; then fail=1; echo "FAIL foreign share target accepted"; fi

# paste: a hostile MIME type is refused before any adb call; the temp file is always removed
: > "$ADB_LOG"
touch "$RUN/paste1"
if (hook_paste "$RUN/paste1" 'image/png;reboot') 2>/dev/null; then fail=1; echo "FAIL bad mime accepted"; fi
check bad-mime-no-adb "$(cat "$ADB_LOG")" ""
check bad-mime-cleanup "$([[ -e $RUN/paste1 ]] && echo left || echo removed)" removed

touch "$RUN/paste2"
(hook_paste "$RUN/paste2" image/svg+xml)
log=$(sed -E 's/clip-[0-9]+/clip-N/g' "$ADB_LOG")
check paste "$log" "push -q $RUN/paste2 $INBOX/clip-N.svg
shell content call --uri $CTL --method clip --arg clip-N.svg --extra mime:s:image/svg+xml
shell input -d 7 keyevent KEYCODE_PASTE"
check paste-cleanup "$([[ -e $RUN/paste2 ]] && echo left || echo removed)" removed

(( fail )) && exit 1
echo "all checks passed"
