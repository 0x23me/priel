# Third-party code

**juist** (github.com/nning/juist), BSD-3-Clause, Copyright (c) 2026, henning mueller.
Priel.app carries `juist` and `juistd` built from [0x23me/juist](https://github.com/0x23me/juist),
a fork of juist with a small change on the `priel` branch. `opnsense/tools/mkpkg` is juist's `packaging/freebsd/mkpkg`, changed in one line.
juist's license and its third-party licenses are in its repository at the version in
`mac/juist/VERSION`.

**Sparkle** (sparkle-project.org), MIT, Copyright (c) 2006-2013 Andy Matuschak, 2006-2017
Sparkle Project contributors and others named in its license. Priel.app carries
`Sparkle.framework` from Sparkle's own release, the version in `mac/sparkle.version`, without its
XPC services, and its license as `Contents/Resources/Sparkle-LICENSE`.

juist's own dependencies (WireGuard and Tailscale's `magicsock`, among others) are listed in
its `THIRD_PARTY_LICENSES`.
