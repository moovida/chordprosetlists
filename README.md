# chordprosetlists

chordprosetlists is a Flutter ChordPro library and concert setlist app for Linux, Android, and iPad. It displays chords above the lyrics and can fit a whole song on screen. On wider displays, it can use multiple columns to keep the sheet larger.

## Linux

Run these commands from the repository root.

```sh
flutter pub get
flutter run -d linux
```

Open **Library sources** and choose the folder containing your songs. Subfolders are included. On the first launch, chordprosetlists opens `$HOME/TMP/SongBook` if it exists. Otherwise it starts with two demo charts. Use **Refresh folder** after editing files or adding songs.

The app reads `.pro`, `.cho`, `.chopro`, `.chordpro`, `.crd`, and `.chord`. It also imports SongBook `.lst` files with the setlist name on the first line and a song title or filename per following line. Reordering a setlist writes to its local playlist file. A setlist created in the app gets a `.lst` file on its first reorder. With a local library, new files go in the song folder. With pCloud, they stay in the app’s local playlists folder. Use **Find song** in the row menu to resolve a missing or ambiguous legacy entry.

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

## Appearance

Open **Appearance** in the top bar and choose **Light**, **Dark**, or **System**. The app saves your choice on the device. **System** follows the device’s appearance setting.

## Playing

- Use the library search or add several songs at once from a setlist. Drag the handles or double-tap a song number and enter its new position. The setlist menu has rename, duplicate, and delete.
- Setlists sort by dates in their names, such as `2026-06-05 Festa Tom` or `2025_10_10 Rehearsal`. Tap **Newest first** or **Oldest first** to reverse the date order. Undated setlists appear alphabetically below the dated ones.
- Open a song directly or select **Play set**. On desktop, the title and controls share a compact overlay in the normal app window. Use **Back** to return to the library or setlist. On mobile, playback opens fullscreen. Tap the sheet to show or hide the controls.
- Swipe left or right or use the keyboard arrow keys to change songs. With the controls visible, you can also use the on-screen arrows or tap the song counter to jump to another song.
- On phones, songs open in scroll mode with lyrics wrapped to the screen width. **Fit whole song** is available in the song controls. In scroll mode you can adjust text size with the size buttons, and the piano button toggles chords.
- Tap the key to transpose. When a chart omits its key, the dialog uses the first chord as a transposition reference. **Apply** changes the key for the current playback session. Select **Save** to transpose the chords and write the new key into the ChordPro file. Every setlist then uses the updated chart. Downloaded pCloud charts are saved as separate offline ChordPro files.

## Editing charts

Choose **Edit song** in the song menu or use the pencil button on the player. The source editor highlights chords, directives, and comments. Use **Preview** on a phone to see the rendered chart. Wider screens show both panes. Save with the button or use Ctrl+S or Command+S.

Edits to a local chart save back to its original file. If another editor changed it in the meantime, your draft stays open. Edits to downloaded pCloud charts save on the device and stay in effect after a sync. To use the latest downloaded version again, select **Restore download** and then **Save**.

## Tests

```sh
flutter analyze
flutter test
flutter test --dart-define=CHORDPROSETLISTS_SAMPLE_FOLDER=/home/hydrologis/TMP/SongBook
```

The optional SongBook test checks the supplied sample collection against an isolated cache.
