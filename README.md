# chordprosetlists

chordprosetlists is a Flutter ChordPro library and concert setlist app for Linux, Android, and iPad. It displays chords above the lyrics and can fit a whole song on screen. On wider displays, it can use multiple columns to keep the sheet larger.

## Linux

Run these commands from the repository root.

```sh
flutter pub get
flutter run -d linux
```

Open **Library sources** and choose the folder containing your songs. Subfolders are included. On the first launch, chordprosetlists opens `$HOME/TMP/SongBook` if it exists. Otherwise it starts with two demo charts. Use **Refresh folder** after editing files or adding songs.

The app reads `.pro`, `.cho`, `.chopro`, `.chordpro`, `.crd`, and `.chord`. It also imports SongBook `.lst` files with the setlist name on the first line and a song title or filename per following line. Imported setlists are editable copies. Use **Find song** in the row menu to resolve a missing or ambiguous legacy entry.

Build the Linux release bundle with Flutter.

```sh
flutter build linux --release
```

Run `build/linux/x64/release/bundle/chordprosetlists` and keep the rest of the bundle alongside it.

If a terminal embedded in a Snap-packaged editor reports a GTK schema error on startup, launch chordprosetlists from your desktop terminal or clear the inherited GTK settings for the app process.

```sh
env -u GSETTINGS_SCHEMA_DIR -u GTK_PATH XDG_DATA_DIRS=/usr/local/share:/usr/share \
  ./build/linux/x64/release/bundle/chordprosetlists
```

## Android and iPad

Use `flutter run -d <device-id>` to install on a connected device. iPad builds require macOS, Xcode, and Apple signing. For an Android test APK, run `flutter build apk --debug`.

1. Register an app in [pCloud My Apps](https://docs.pcloud.com/my_apps/) and add `eu.gantdev.chordprosetlists://oauth` under **Redirect URIs**. Use the app key as the client ID. chordprosetlists uses pCloud’s [client-side OAuth flow](https://docs.pcloud.com/methods/oauth_2.0/authorize.html).
2. In chordprosetlists, open **Library sources → Set up pCloud**. Enter the client ID and the pCloud folder path, such as `/SongBook`. Select **Connect and sync**. To prefill the ID at build time, pass `--dart-define=PCLOUD_CLIENT_ID=<id>`.
3. Use **Sync now** in Library sources to pull changes. Downloaded charts are available offline, and a failed sync keeps the previous download. Setlist edits and transpositions are stored on the device.

## Playing

- Use the library search or add several songs at once from a setlist. Drag the handles to change the playing order. The setlist menu has rename, duplicate, and delete.
- Open a song directly or select **Play set**. Swipe left or right, use the on-screen arrows, or use the keyboard arrow keys. Tap the song counter to jump to a later song.
- **Fit whole song** adapts the sheet to the screen. Switch to scroll mode for larger text and adjust with the text size buttons. Use the piano button to toggle chords.
- Tap the key to transpose. When a chart omits its key, the dialog uses the first chord as a transposition reference. The app saves the key change for that setlist slot, or for the library entry when opened from the library. Source charts remain untouched.

## Tests

```sh
flutter analyze
flutter test
flutter test --dart-define=CHORDPROSETLISTS_SAMPLE_FOLDER=/home/hydrologis/TMP/SongBook
```

The optional SongBook test checks the supplied sample collection against an isolated cache.
