#!/bin/sh
# Runs Resources/juistd-launch with its paths moved into a scratch directory and stand-ins for
# juistd and priel-dns, and your own user for _juist: the switch starts and stops juistd, a crash is
# restarted, TERM stops all, without its user juistd is not started, and the list of subnets left
# out reaches juistd, from a file root owns alone, and again after a HUP.
set -eu
src="$(cd "$(dirname "$0")/.." && pwd)/Resources/juistd-launch"
t=$(mktemp -d)
launch=
trap '[ -z "$launch" ] || kill "$launch" 2>/dev/null || true; rm -rf "$t"' EXIT
fail() { echo "FAIL: $*" >&2; cat "$t/log" >&2; exit 1; }
mkdir -p "$t/here" "$t/state"
sed -e "s|/Library/PrivilegedHelperTools/me.0x23.priel|$t/here|" \
	-e "s|/Library/Application Support/Priel|$t/state|" \
	-e "s|/etc/priel/juistd.flags|$t/flags|" -e "s|^subnets=/etc/priel/subnets$|subnets=$t/subnets|" \
	-e "s|launchctl kill HUP system/me.0x23.priel.juistd|true|" \
	-e "s|/var/log/juistd.log|$t/juistd.log|" -e "s|10485760|100|" \
	-e "s|/var/db/juist|$t/db|g" -e "s|/var/run/juist|$t/run|g" \
	-e "s|^user=_juist|user=$(id -un)|" -e "s|-g \"\$user\"|-g $(id -gn)|g" "$src" > "$t/launch"
cat > "$t/here/juistd" <<EOF
#!/bin/sh
echo "juistd \$*" >> "$t/log"
trap 'echo "juistd stopped" >> "$t/log"; exit 0' TERM
while :; do sleep 0.2; done
EOF
cat > "$t/here/priel-dns" <<EOF
#!/bin/sh
echo "dns \$1" >> "$t/log"
EOF
chmod 755 "$t/here/juistd" "$t/here/priel-dns"
printf '%s\n' '--no-dht' > "$t/flags"
chmod 644 "$t/flags"
printf '%s\n' 'inside 10.23.0.0/16' > "$t/subnets"
chmod 644 "$t/subnets"
grep -q "^subnets=$t/subnets$" "$t/launch" || { echo "FAIL: the test's sed no longer matches juistd-launch" >&2; exit 1; }
: > "$t/log"

# Waits up to five seconds for the log to hold a line matching $1, $2 times.
until_log() {
	for _ in $(seq 50); do
		[ "$(grep -c -- "$1" "$t/log")" -ge "${2:-1}" ] && return 0
		sleep 0.1
	done
	fail "no \"$1\" (x${2:-1}) in the log"
}

# A log over the (here) 100-byte limit is rotated on the first tick.
head -c 300 /dev/zero > "$t/juistd.log"
sh "$t/launch" 2>>"$t/log" &
launch=$!
sleep 1.5
grep -q juistd "$t/log" && fail "juistd started with the switch off"
[ "$(wc -c < "$t/juistd.log.1")" -eq 300 ] && [ ! -s "$t/juistd.log" ] || fail "log not rotated"

touch "$t/state/on"
until_log "^juistd --home"
until_log "^dns start"
[ "$(stat -f '%Lp %Su' "$t/db")" = "700 $(id -un)" ] || fail "home not made the user's, 0700"
[ "$(stat -f '%Lp %Su' "$t/run")" = "755 $(id -un)" ] || fail "socket directory not made the user's, 0755"
# The flags file is not root's here, so it is ignored, and said so.
grep -q -- "--no-dht" "$t/log" && fail "used a flags file root does not own"
grep -q -- "--leave-out" "$t/log" && fail "used a list root does not own"
grep -q "ignoring $t/subnets" "$t/log" || fail "did not say it ignored a list root does not own"
rm "$t/state/on"
until_log "^juistd stopped"
until_log "^dns stop"

touch "$t/state/on"
until_log "^juistd --home" 2
pkill -f "$t/here/juistd"
until_log "exited with" 1
# Restarted after its pause, as the switch is still on.
for _ in $(seq 150); do [ "$(grep -c '^juistd --home' "$t/log")" -ge 3 ] && break; sleep 0.1; done
[ "$(grep -c '^juistd --home' "$t/log")" -ge 3 ] || fail "juistd not restarted after it died"

kill -TERM "$launch"
wait "$launch" || true
until_log "^juistd stopped" 2
pgrep -f "$t/here/juistd" >/dev/null && fail "juistd still running after TERM"

# Without its user, juistd is not started, and that is said once.
sed "s|^user=.*|user=_priel_no_such_user|" "$t/launch" > "$t/launch-nouser"
: > "$t/log"
sh "$t/launch-nouser" 2>>"$t/log" &
launch=$!
sleep 2.5
grep -q "^juistd --home" "$t/log" && fail "juistd started without its user"
[ "$(grep -c "no _priel_no_such_user user" "$t/log")" -eq 1 ] || fail "the missing user not said exactly once"
kill -TERM "$launch"
wait "$launch" || true

# With the test's user in root's place: leave-out writes the list, refusing what is no prefix, the
# launcher hands it to juistd, and a HUP restarts juistd with the list as it is then.
sed "s|^owner=0$|owner=$(id -u)|" "$t/launch" > "$t/launch-owned"
grep -q "^owner=$(id -u)$" "$t/launch-owned" || fail "the test's sed no longer matches juistd-launch's owner"
for bad in "inside 10.23.0.0" "inside 10.23.0.0/33" "always 10.023.0.0/16" "sometimes 10.0.0.0/8" "inside" \
	"always 10.0.0.0/8;rm" "inside fd12:::/48"; do
	# shellcheck disable=SC2086
	if sh "$t/launch-owned" leave-out $bad 2>/dev/null; then fail "leave-out took \"$bad\""; fi
done
grep -q '^inside 10.23.0.0/16$' "$t/subnets" || fail "a refused leave-out changed the list"
sh "$t/launch-owned" leave-out inside 10.23.0.0/16 always 10.99.0.0/16 always fd12::/32
[ "$(grep -cv '^#' "$t/subnets")" = 3 ] && grep -q '^always fd12::/32$' "$t/subnets" || fail "leave-out did not write the list"
[ "$(stat -f '%Lp %Su' "$t/subnets")" = "644 $(id -un)" ] || fail "the list is not the owner's, 0644"
printf '%s\n' '# a comment' 'never 10.1.0.0/16' >> "$t/subnets"
: > "$t/log"
sh "$t/launch-owned" 2>>"$t/log" &
launch=$!
until_log "^juistd --home"
# The flags file is the owner's here too, and comes after.
grep -q -- "^juistd --home .* --leave-out inside:10.23.0.0/16 --leave-out 10.99.0.0/16 --leave-out fd12::/32 --no-dht$" "$t/log" ||
	fail "juistd not given the list"
grep -q 'skipping "never 10.1.0.0/16"' "$t/log" || fail "a line of no kind not said"
sh "$t/launch-owned" leave-out always 10.0.0.0/8
kill -HUP "$launch"
until_log "^juistd stopped"
until_log "^juistd --home" 2
grep '^juistd --home' "$t/log" | tail -n 1 | grep -q -- "juistd.sock --leave-out 10.0.0.0/8 --no-dht$" ||
	fail "juistd not restarted with the new list"
# An empty list leaves nothing out.
sh "$t/launch-owned" leave-out
kill -HUP "$launch"
until_log "^juistd --home" 3
[ "$(grep '^juistd --home' "$t/log" | tail -n 1 | grep -c -- --leave-out)" = 0 ] || fail "an empty list still left something out"
kill -TERM "$launch"
wait "$launch" || true
pgrep -f "$t/here/juistd" >/dev/null && fail "juistd still running after TERM"
echo "juistd-launch: ok"
