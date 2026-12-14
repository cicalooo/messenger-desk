# messenger-desk

Runs the official Messenger Android app from your phone in its own Linux desktop window.
It uses [scrcpy](https://github.com/Genymobile/scrcpy) and an Android virtual display. Nothing
signs in on the web: the app on the phone does all the messaging, encryption and calls.

- Messenger opens in its own resizable window, while your phone shows something else or stays locked.
- Copy and paste text both ways.
- **Ctrl+V pastes an image** from the Linux clipboard into a chat. Stock scrcpy can't do this.
- **Drag files onto the window** to open Messenger's "Send to…" screen with them.
- **Links tapped in the window open in your Linux browser.** Links tapped on the phone keep using the phone's browser.
- Connect over USB or Wi-Fi. Wi-Fi pairing uses a QR code, and the window reconnects by itself.

Linux only (Wayland or X11). The phone needs Android 14 or later.

## Requirements

- On Linux:
  - `android-tools` (adb), `meson`, `ninja`, `sdl3`, `ffmpeg`, `libusb`
  - Python 3
  - `qrencode`, for Wi-Fi pairing only
- To build the companion app:
  - JDK 17 or later
  - Android SDK with build-tools `37.0.0` and platform `android-37.2`, in `~/Android/Sdk` or `$ANDROID_HOME`
- On the phone: USB debugging or Wireless debugging enabled, and Messenger installed.

## Build

```sh
./build-scrcpy.sh      # scrcpy v5.1 + scrcpy-hooks.patch, built in build/ (not installed)
companion/build.sh     # companion/build/companion.apk (no Gradle)
./test.sh              # self-checks, no device needed
```

## Use

```sh
./messenger pair       # once, for Wi-Fi: scan the QR code under
                       # Developer options > Wireless debugging > Pair device with QR code
./messenger            # opens the window; extra arguments go to scrcpy, e.g. --keyboard=sdk
```

On each start, `messenger` does the following:
1. Checks for Android 14+.
2. Picks the first app from `app-ids.txt` that is installed on the phone.
3. Installs or updates the companion app.
4. Opens the window, and restarts it after a disconnect.

Closing the window moves Messenger back to the phone's screen.

| Setting | Effect |
|---|---|
| `app-ids.txt` | Messenger app ids in order of preference, e.g. `com.facebook.orca`, or a clone's id |
| `MESSENGER_IMAGE_PASTE=0` | Use this if your Messenger build won't accept pasted images. Ctrl+V then opens the share screen with the image instead |
| `MESSENGER_SHARE_TARGET=pkg/cls` | Pick one share activity, if several of the app's activities accept shared files |
| `ANDROID_SERIAL` | Choose the device when more than one is connected |

**Links:** make "Messenger desktop companion" the phone's default browser. The setting is under
Settings > Apps > Choose default apps > Browser app. The browser you had before keeps handling
links tapped on the phone itself.

**Desktop entry:** link the script into your path, then install the entry:

```sh
ln -s "$PWD/messenger" ~/.local/bin/messenger
cp messenger.desktop ~/.local/share/applications/
```

## How it works

- **`scrcpy-hooks.patch`** changes scrcpy's client file `app/src/input_manager.c` and its header. With
  `SCRCPY_HOOK` set:
  - **Image paste:** Ctrl+V with an image on the Linux clipboard saves the image to a private
    temporary file and runs `$SCRCPY_HOOK paste <file> <mime>`.
  - **Empty paste:** an empty Linux clipboard no longer wipes the phone's clipboard.
  - **Drop:** dropped files are collected and passed to one `$SCRCPY_HOOK drop <files…>` call.
- **`companion/`** is a small Android app with no Gradle and no dependencies. It is needed because
  adb's shell user can't own a `content://` URI. It holds no data permission; Internet access is
  used only for the link tunnel on 127.0.0.1.
  - **`Ctl`:** a command provider that only adb's shell user can call. It handles `init`, `session`,
    `clip` (puts an image on the phone clipboard) and `stage` (prepares files for sharing).
  - **`Inbox`:** a read-only file provider that serves the pushed files to Messenger.
  - **`Share`:** an invisible activity that sends a staged set of files to Messenger.
  - **`Link`:** the browser entry point. A link opened on the desktop window's display goes through
    `adb reverse` to `link-listener.py`, which runs `xdg-open` on Linux. Any other link goes to the
    phone's browser.
- **`link-listener.py`** accepts only `http(s)` links sent with a random per-session token.
- **`messenger`** is the launcher and the hook handler. Every name and value it puts on the adb
  command line is checked first.

## Known issue: Android 17 sleeps the window with the phone (pinned)

scrcpy creates its virtual display with `FLAG_OWN_DISPLAY_GROUP`, which should give the display
its own power state. Android 17's "separate timeouts" feature (aconfig flag `separate_timeouts`)
ignores that flag for virtual displays. Its `DisplayGroupAllocator` places them in the default
display group. The window's display then sleeps whenever the phone sleeps, and shows an empty
window.

Current workaround: on launch, `messenger` wakes the phone and runs scrcpy with
`--turn-screen-off`. The phone stays awake with its own screen off, and the window stays live.
The limits:
- The phone can't sleep normally while the window is open.
- Pressing the power button freezes the window until the phone wakes.

Possible proper fixes, neither implemented yet:
- **On a rooted phone:** turn off `separate_timeouts` with `aflags`.
- **Without root:** have scrcpy create the display through an Android virtual device
  (`VirtualDeviceManager`), whose displays get their own display group.

## Not affiliated

Messenger is a trademark of Meta Platforms, Inc. This project is not affiliated with Meta. It
runs the unmodified official app on your own phone and does not talk to Meta's services itself.
`scrcpy-hooks.patch` modifies [scrcpy](https://github.com/Genymobile/scrcpy), which is under the
Apache License 2.0.
