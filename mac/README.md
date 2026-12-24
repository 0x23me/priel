# Priel for the Mac

A Swift package: `JuistKit` (juistd's socket and its CBOR, the status, the tunnel's 64-bit
interface counters, the switch, the split DNS list, the list of subnets left out) and `Priel`
(the SwiftUI `MenuBarExtra` app, and `Helper.swift`, which installs what root runs). `juist/` holds the juist version and `build.sh`, which
builds `juist` and `juistd` for arm64 and x86_64 from that tag of
[0x23me/juist](https://github.com/0x23me/juist).

```sh
just test                 # unit tests, and the two root scripts against scratch directories;
                          # JUIST_LIVE_TESTS=1 adds the ones against a running juistd
just install              # build juist if needed, bundle, sign, copy to /Applications, start
just release 0.1.0        # bundle, notarize and staple into dist/, by hand
```

Signing uses the "Developer ID Application" identity in your keychain
(`JUIST_SIGN_IDENTITY` names another). Notarizing uses an App Store Connect API key when
`PRIEL_NOTARY_KEY` names its `.p8` (with `PRIEL_NOTARY_KEY_ID` and `PRIEL_NOTARY_ISSUER`), and
otherwise a `notarytool` keychain profile named `priel` (`PRIEL_NOTARY_PROFILE` names another),
stored once with `xcrun notarytool store-credentials priel`.

`.build/debug/Priel --shot connected|several|reader|join light|dark <file.png>` shows the window
with a made-up network (laptop-01, lab, gate) and saves a picture of it, which is how the
pictures on the site are made, in a virtual machine. It is in a debug build only (`swift build`).

## Releasing

CI does it, from a tag. Put the version in `VERSION`, commit, then push an annotated tag whose
message is the release notes:

```sh
git tag -a v0.3.0 -m "What changed, in Markdown"
git push origin main v0.3.0
```

`.github/workflows/release.yml` checks the tag against `VERSION`, runs the tests, builds juist
from the fork, signs, notarizes and staples the app on the Mac mini, signs the update feed, builds the OPNsense
plugin packages, publishes the release with both and what they were built with, and puts the
cask into `0x23me/homebrew-tap`. The secrets it needs are listed at its top.

## Updates

A release updates itself with [Sparkle](https://sparkle-project.org), from the `appcast.xml` on
the latest GitHub release. Development builds have no feed and contact nobody. The app takes only
a feed and a zip signed with the update key. `sparkle.version` and `sparkle.sha256` pin the
framework, which `Scripts/sparkle.sh` downloads and checks.

After an update Priel shows Update for juistd if it changed, which asks for the password; until
then the earlier juistd keeps running.

### The update key

```sh
swift Scripts/appcast.swift key --output ~/priel-update-key
```

The public key it prints goes into `sparkle_public_key` in `Scripts/bundle.sh`. The file holds the
private key: store it as the secret `SPARKLE_PRIVATE_KEY` of the GitHub environment `updates`,
which only lets in tags `v*`, keep a copy offline, and delete the file. Without the key no update
can be signed for the copies already installed; they need the next version by hand.

## The juist fork

[0x23me/juist](https://github.com/0x23me/juist) is upstream juist with a small change on the
`priel` branch, tagged `vX.Y.Z-priel.N`: juistd's `--leave-out PREFIX`, repeatable, keeps the
peers' subnets inside PREFIX out of the tunnel, and `--leave-out inside:PREFIX` does so only while
the Mac is on a network inside PREFIX, by its interfaces' addresses and netmasks. An entry adds no
route and reaches no further than its prefix: a subnet wider than it is routed but for the
prefix. The status says which entry left a subnet out, as its `why`. Without the option juistd
routes subnets as upstream does, leaving out only what the Mac's own routes cover
(`daemon/leaveout.go`, `daemon/leaveout_test.go`).

Up to `v0.29.0-priel.1` the fork instead left a subnet out, on macOS, whenever the Mac was on a
network inside that subnet. That is now the list holding `inside SUBNET` for each subnet, which
is what the update from such a Priel writes: `Helper.swift`'s install, finding a
`juistd-launch` that knows no list and no `/etc/priel/subnets`, has the new one write those
entries for the subnets juistd's status lists at that moment. A new install starts with an
empty list.

Until 0.29 the branch also carried the darwin build tag fix and the per-peer handshake and
bytes, which upstream now has; the bytes are `PeerReach` keys 14 and 15, the handshake 13,
in every status answer, the bytes zero to anyone but the operator.

## The daemon

Root never runs a file inside the app, which your user can rewrite. Switching on the first
time, and after an update, runs `Helper.swift`'s install as root through the password prompt:
it copies `juist`, `juistd`, `juistd-launch` and `priel-dns` into
`/Library/PrivilegedHelperTools/me.0x23.priel`, strips ACLs and file flags, makes root the
owner, checks each against `identifier "me.0x23.priel.<tool>"` and the app's own Developer ID
team, and writes `/Library/LaunchDaemons/me.0x23.priel.juistd.plist` running that copy of
`juistd-launch`. It then makes the hidden user `_juist` if there is none, as juist's own
installer does, gives it `/var/db/juist` if an earlier Priel left that root's, and stops and
disables juist's own LaunchDaemon `io.nning.juist.juistd` if there is one, which would run the
same device from the same folder. The app compares code directory hashes to tell whether the
copy is its own.

`juistd-launch` keeps juistd running while `/Library/Application Support/Priel/on` exists, a
file of the installing user's that the app creates and removes: the switch. It makes
`/var/db/juist` (0700) and `/var/run/juist` (0755, as the app and the command line read the
0666 socket inside) `_juist`'s, runs juistd with `--home /var/db/juist --socket
/var/run/juist/juistd.sock` and what `/etc/priel/juistd.flags` adds, if root owns
that file and no one else can write it, calls `priel-dns` as juistd starts and stops, and
rotates `/var/log/juistd.log` at 10 MB. It checks the switch once a second. The list of subnets
left out, `/etc/priel/subnets` ("always PREFIX" and "inside PREFIX" lines, read under the same
rule as the flags), becomes juistd's `--leave-out` options; `juistd-launch leave-out
[always|inside PREFIX]...`, which the app runs as root, replaces it and sends the daemon a HUP,
on which the launcher restarts juistd to take it. Started as root,
juistd keeps a helper as root for `utun100`, its addresses, routes and pf anchors, and runs the
daemon as `_juist`; without that user the launcher does not start it.

## Upgrading juist

1. In a clone of the fork: fetch upstream's new tag, `git rebase --onto vNEW vOLD priel`, fix what
   conflicts, run `go test ./ipc ./daemon` with a short `TMPDIR` (unix socket paths are limited
   to 104 bytes), tag `vNEW-priel.1` and push the branch and the tag. Run
   `go test ./internal/underlay ./cmd/juistd -run 'LeaveOut|Help|BadArguments|ManPage'` too:
   several of `cmd/juistd`'s other tests assume Linux and fail on a Mac, upstream as here.
2. Put that tag in `juist/VERSION` and `just install`; Priel then shows Update, which installs
   the new juistd as root and restarts it.
3. Capture the status again and run the tests, which fail when juistd's status changed in a way
   the app reads: `just capture operator` as the operator; for the view of a
   user who is not, as one who cannot read your home folder,
   `cp Scripts/capture-status.py /tmp/ && cd /tmp && sudo -u nobody python3 capture-status.py reader --out /tmp`
   and move `/tmp/reader.cbor` into `Tests/JuistKitTests/Fixtures/`. Replace names and
   addresses in new fixtures before committing them. Then `just test`.
