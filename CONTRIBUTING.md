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
| `Sources/Core` | C library: `vitals` reads the sensors and counters, `storage` the SSD, `ports` what is plugged in, `smc` talks to the sensor chip, `battery` holds the wear model |
| `Sources/CLI` | the terminal tool |
| `Sources/App/Model` | what the app knows: readings, sampling, the sentence of the overview, heat alerts, updates, the steps of the guide |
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

1. Update `CHANGELOG.md` and the version in `Resources/Info.plist`, and merge that into `main`.
2. Tag that commit `vX.Y.Z` and push the tag.

`.github/workflows/release.yml` does the rest: it builds and tests the tag, attests the files, and creates the release with the notes from `CHANGELOG.md`. It stops if the tag does not match `Info.plist`, is not on `main`, or has no notes. `install.sh` and the update button rely on the tag and on the names of the files in `build/dist`. The button offers whatever GitHub calls the latest release.
