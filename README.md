# Ensaio

> [Versão em português](README.pt-BR.md)

Free, open-source rehearsal app for bands: plays songs split into stems, changes key and speed in
real time, shows the chords, loops sections and records vocals and instruments on top. Runs on
Android, iOS, Windows, Linux and macOS.

Ensaio is meant as a free alternative to paid stem-separation apps, aimed at volunteer church and
community bands that rehearse on a tight budget.

The backend that separates the stems lives in
[ensaio-api](https://github.com/gabrielfcalixto/ensaio-api).

## Features

- Library with real-time processing status
- Player with all stems in sync (vocals, drums, bass, guitar, piano, other)
- Per-stem volume, mute (M) and solo (S)
- Rehearsal mode: one tap removes just your instrument so you can play along
- Key from -6 to +6 semitones, with the key name updated
- Speed from 50% to 150% without changing pitch, showing the resulting BPM
- Current chord highlighted plus the next three, already transposed
- A-B loop
- Hi-fi audio: lossless 24-bit / 44.1 kHz FLAC, or AAC 256 kbps to save data
- High-quality pitch shifting (optional): the server transposes with Signalsmith instead of the player
- Record on top: vocals, electric or acoustic guitar, bass, keys or any instrument, with count-in,
  level meter and input selection (audio interface, USB microphone)
- Record with the song slowed down or in another key: the take is converted back to the original
- Record an idea: record from scratch; it goes to the library with BPM, key and chords detected
- Desktop: two-column layout and keyboard shortcuts

| Platform | Player | Real-time pitch |
|---|---|---|
| Android | ExoPlayer (just_audio) | yes |
| Windows, Linux, macOS | libmpv (just_audio_media_kit) | yes |
| iOS | AVPlayer (just_audio) | no: the server returns transposed stems |

Hi-fi mode (FLAC) has not been tested on iPhone yet. If a stem does not play there, use the
Data saver mode in Settings.

## Recording

1. Open a song and tap the microphone.
2. Choose the instrument and whether you want a one-bar count-in, then tap Record.
3. The song plays while recording. With a loop set, it starts at the beginning of the loop.
4. Stop, and the take shows up in the mixer as a new stem, with volume, mute, solo and delete.

The app records lossless WAV with automatic gain, echo cancellation and noise suppression turned
off, so the dynamics are not flattened and the instrument's harmonics are not cut.

Tips for a good recording:
- Use wired headphones. Speakers leak the song into the take; Bluetooth headphones add 150 ms or more.
- Adjust latency compensation in Settings. If the take lags behind the song, increase the value.
  Start with 0 to 30 ms for an audio interface on a PC, 80 to 200 ms on Android phones and 20 to
  60 ms on iPhone.
- Guitar and bass: plug into an audio interface and select it in Settings > Input, in mono.

## Desktop shortcuts

| Key | Action |
|---|---|
| Space | play / pause |
| Left / Right | back / forward 5 s |
| Up / Down | raise / lower key |
| `[` / `]` | speed -5% / +5% |
| L | set loop start and end |
| Esc | clear loop |

In the library, right-click a song to delete it. On mobile, long-press.

## Running

Requires Flutter 3.27 or newer.

```bash
bash setup.sh        # once: generates android/, ios/, windows/, linux/, macos/ and applies permissions
                     # (internet, microphone, minSdk 23 on Android)
```

On Windows, run `setup.sh` from Git Bash.

```bash
flutter run -d windows --dart-define=API_URL=http://localhost:8000
flutter run -d linux   --dart-define=API_URL=http://localhost:8000
flutter run -d macos   --dart-define=API_URL=http://localhost:8000
flutter run -d android --dart-define=API_URL=http://YOUR_IP:8000
```

On the Android emulator, the default `http://10.0.2.2:8000` already points to your PC. On a phone,
use your PC's IP on the local network. The address can also be changed inside the app, from the
settings icon.

### Platform dependencies

- **Linux:** `sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev mpv pulseaudio-utils ffmpeg`
  (the last two are used for recording)
- **Windows:** Visual Studio 2022 with "Desktop development with C++"
- **macOS / iOS:** Xcode

### Building installers

```bash
flutter build apk --release
flutter build windows --release
flutter build linux --release
flutter build macos --release
```

GitHub Actions does this on every push to `main`: it runs `flutter analyze` and the tests, builds
for Android, Windows, Linux and macOS, and uploads the files under the Actions tab, in Artifacts.

## Structure

```
lib/
  main.dart                 theme and desktop audio initialization
  api.dart                  backend HTTP client
  models.dart               song, analysis, chords
  settings.dart             server address and API key
  audio/stem_mixer.dart     stem sync, mix, key, speed, loop
  audio/take_recorder.dart  lossless WAV recording
  music/chords.dart         chord transposition and stem names
  screens/                  library, player, record idea and settings
  widgets/recording.dart    recording setup, count-in and level meter
  widgets/responsive.dart   max width for large screens
test/
  chords_test.dart
```

Platform folders (`android/`, `windows/` etc.) are generated by `setup.sh` and kept out of git.
To customize the icon, name or signing, remove them from `.gitignore` and commit them.

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

Released under the [MIT License](LICENSE).
