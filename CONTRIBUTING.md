# Contributing

You need Apple silicon, macOS 14 or later and Apple's Command Line Tools. There are no other dependencies.

```sh
make            # build the app and the terminal tool into build/
make test       # run the tests; they need no sensors
make install    # install both for your user
make dist       # package a release into build/dist
```

## Where things are

| Folder | Contents |
|---|---|
| `Sources/Core` | C library: `vitals` reads the sensors and counters, `storage` the SSD, `ports` what is plugged in, `apps` what each open app takes, `smc` talks to the sensor chip, `battery` holds the wear model |
| `Sources/CLI` | the terminal tool |
| `Sources/App/Model` | what the app knows: readings, sampling, the sentence of the overview, heat alerts, which apps to quit or reopen, when an app that runs light gets the performance cores, updates, the steps of the guide |
| `Sources/App/Views` | one file per page or window |
| `Sources/App/Drawing` | charts, meters, colors and number formats |
| `Sources/App/Support` | appearance, language, temperature unit, and screenshots for the documentation |
| `Resources` | `Info.plist`, the app icon and the translations |
| `Scripts` | draws the app icon (`make icon`) |
| `Tests` | the wear model, the ports and what is plugged into them, the SSD, the drawings of the Macs, the heat alarm, the sentence of the overview, updating and the translation |

The app and the terminal tool both use `Sources/Core`; it knows nothing about either. It is not thread-safe, so the app calls it from one serial queue, in `Sampler`.

## Rules worth knowing

- **No administrator rights.** Every feature must work for a standard user.
- **Measure only what is on screen.** `Model.updateDemand` lists what each view needs. A new number goes there too, or it stays empty.
- **The guide points at real parts.** It finds them by `.guide(…)`, so keep that modifier when you change a view. `defaults delete io.github.greenearth2003.macvitals guideSeen` shows the guide again at the next launch.
- **No network connections**, except to look for and download an update after a click (`Release.swift`).
- **Names from devices are not to be trusted.** A device or program chooses its own name. In the core, read such text with `copy_text`, which removes control characters.
- **Blue is data.** Yellow and red (`Condition.Level.color`) only mean that something needs attention, and always come with an icon or a word.
- **Two languages.** Every text in the app goes through `tr("English text")`, with its Vietnamese in `Resources/vi.lproj/Localizable.strings`. Show numbers with `fmt` and temperatures with `Format.temp`, `temp0` or `temp1`: measurements are always in °C. `make test` finds missing translations.
- Do not publish the output of `ioreg` or screenshots made with other tools: they can contain serial numbers. `MacVitals --snapshot FOLDER` makes clean ones.

## Support for a new chip

For the ports, compare `macvitals --ports` with what is plugged in. For temperatures, run `macvitals --sensors`, and compare with the tables in `choose_sensor_keys` in `Sources/Core/vitals.c`.

## Releasing

Development happens on `main`. The `release` branch holds what was published, and every merge into it publishes a version:

1. On `main`, describe the version in `CHANGELOG.md`, and raise it in `Resources/Info.plist` for a new feature or a big change.
2. Wait until CI on `main` has passed. Then open a pull request from `main` to `release`, and merge it with "Create a merge commit". Squashing would make the two branches drift apart.

`.github/workflows/release.yml` then builds and tests, attests where the files come from, tags `vX.Y.Z`, and creates a GitHub release with the app, the terminal tool, their checksums and `install.sh`. Nothing is published if a test fails. Do not push version tags by hand.

GitHub is sometimes short of macOS machines and gives up on a run after 15 minutes. `.github/workflows/retry.yml` then asks again, up to three times. It leaves runs alone that had a machine and failed.

The version is the one in `Info.plist` if it has no tag yet. If it has not been raised, it is the one after the newest tag: 3.0.0 is followed by 3.0.1. Without a section in `CHANGELOG.md`, the release lists the commits. `Scripts/next-version.sh` shows which version would come next.

`install.sh`, the install commands in the README and the update button rely on the tag and on the names of the files. `SHA256SUMS` lists only the app and the terminal tool, because those commands check every file it names. The button offers whatever GitHub calls the latest release.
