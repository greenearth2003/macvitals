# Installing MacVitals: instructions for a coding agent

You are installing a system monitor on the user's Mac: `MacVitals.app` in `~/Applications` and the `macvitals` command in `~/.local/bin`. Everything happens inside the user's home folder.

**Ground rules**

- Never use `sudo`. No step needs it. If something seems to, stop and tell the user.
- Do not turn off Gatekeeper or remove quarantine attributes. If macOS or a company policy blocks the app, tell the user and stop.
- Change nothing beyond the steps below. Ask before editing a shell profile or turning on "Open at login".

## 1. Check the Mac

```sh
uname -m                                    # must print arm64
sw_vers -productVersion                     # must be 14.0 or later
xcode-select -p && xcrun --find swiftc      # both succeed: building from source is possible
```

If the first or second check fails, MacVitals cannot run on this Mac: say so and stop. (`uname -m` prints `x86_64` in a terminal running under Rosetta; `sysctl -n hw.optional.arm64` prints `1` if the Mac has Apple silicon.)

If `~/Applications/MacVitals.app` already exists, this is an update. From version 3.0.0 on, the user can do that alone: Settings, "Check for Updates…". Otherwise ask the user to quit MacVitals first.

## 2. Install, one of two ways

**A. From source.** Prefer this when the third check succeeded, because the user can read what is built. It takes about a minute.

```sh
git clone https://github.com/greenearth2003/macvitals.git "$HOME/macvitals"
make -C "$HOME/macvitals" install
```

If `~/macvitals` already exists, look at it first: if it is this repository, run `git -C "$HOME/macvitals" pull --ff-only`; otherwise clone somewhere else.

**B. Ready-made.** Use this when there are no Command Line Tools, or when building fails. Do not start `xcode-select --install` without asking: it opens a dialog and downloads a lot.

```sh
cd "$(mktemp -d)" &&
curl -fsSL --remote-name-all https://github.com/greenearth2003/macvitals/releases/latest/download/{MacVitals-arm64.zip,macvitals-cli-arm64.tar.gz,SHA256SUMS} &&
shasum -a 256 -c SHA256SUMS &&
mkdir -p ~/Applications ~/.local/bin &&
ditto -xk MacVitals-arm64.zip ~/Applications &&
tar -xzf macvitals-cli-arm64.tar.gz -C ~/.local/bin macvitals
```

Both checksum lines must say `OK`. If not, stop: do not install the files.

## 3. Verify

```sh
~/.local/bin/macvitals --once               # prints one screen of readings
codesign --verify ~/Applications/MacVitals.app && echo "app is intact"
open ~/Applications/MacVitals.app
```

`--once` must exit with status 0 and show a CPU temperature between about 30 and 110 °C. Some sensors may say `n/a`: sensor names differ per chip, and only the plain M4 and M5 and the CPU temperatures of a MacBook Air M2 were checked on real machines. If every temperature is `n/a`, tell the user, and suggest opening an issue with the output of `macvitals --sensors`.

## 4. Finish

- `command -v macvitals` finds nothing? Offer to add `~/.local/bin` to the path, and do it only if the user agrees: `echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zprofile`
- Ask when the user started using this battery (usually when they bought the Mac). The wear estimate depends on it, and otherwise guesses from the age of the user account. Save it with `~/.local/bin/macvitals --battery --since YYYY-MM`.
- Tell the user: the app also lives in the menu bar and stays there when its window is closed; the picture-in-picture button at the top right opens a floating window; the VI/EN button next to it switches between Vietnamese and English; Settings has "Open at login", °C or °F, and the temperature limits for heat alerts, and "Check for Updates…", which is the only thing that goes online. On first launch a short guide opens; the user can skip it. After it, macOS asks whether MacVitals may send notifications; the user has to answer that themselves.

## If something goes wrong

| Symptom | What to do |
|---|---|
| `redefinition of module 'SwiftBridging'` | The Makefile works around this. Make sure you build with `make`, not by calling `swiftc` yourself. |
| Other build errors | Use way B, and show the user the first error. |
| "Apple could not verify MacVitals" | The zip was downloaded with a browser. Use way A, or the `curl` commands of way B. |
| The app is killed or blocked at launch | Probably a company policy. Do not work around it; the user has to ask their IT department. |

## Uninstall

Ask the user to quit MacVitals, then:

```sh
rm -r ~/Applications/MacVitals.app ~/.local/bin/macvitals
```

Battery history stays in `~/Library/Application Support/macvitals`. Delete that folder only if the user asks for it.
