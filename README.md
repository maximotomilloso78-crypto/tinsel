<p align="center">
  <img src="docs/icon.png" width="128" alt="Tinsel icon">
</p>

<h1 align="center">Tinsel</h1>

<p align="center">
  <b>A Christmas theme for your Mac's desktop.</b><br>
  A living winter scene, string lights under the menu bar, and snow that piles up on your open windows.
</p>

<p align="center">
  <a href="https://github.com/maximotomilloso78-crypto/tinsel/releases/latest/download/Tinsel-Setup.pkg"><img src="https://img.shields.io/badge/Download_for_macOS-111111?style=for-the-badge&logo=apple&logoColor=white" alt="Download for macOS"></a>
</p>

<p align="center">
  <a href="https://github.com/maximotomilloso78-crypto/tinsel/releases/latest"><img src="https://img.shields.io/github/v/release/maximotomilloso78-crypto/tinsel?label=version&color=111111" alt="Latest version"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111111" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Swift-111111?logo=swift&logoColor=white" alt="Written in Swift">
  <img src="https://img.shields.io/badge/price-free-2ea44f" alt="Free">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-111111" alt="MIT license"></a>
</p>

<p align="center">
  <img src="docs/desktop.jpg" alt="A snowy night on the desktop: northern lights, a cabin and a lit tree, string lights along the top, and snow lying on a window">
</p>

## What it does

- **A living winter scene.** Falling snow, northern lights, a cabin with a smoking chimney, a lit
  tree and a snowman, behind your icons and widgets. The sky follows the time of day.
- **A countdown in the stars.** The days left until Christmas are drawn as a constellation. On the
  day itself it becomes a Christmas tree, and after that it counts down to New Year.
- **String lights.** They hang below the menu bar and around the notch, and swing when your pointer
  brushes past. They pull themselves up when a window needs the room, and disappear in full screen.
  Turn on *Ring Bells When Touched* and each light plays the next note of "Jingle Bells".
- **Snow on your windows.** It builds up along the top of open windows. Move one and it slides off.
- **A sleigh** that flies past now and then, more often on Christmas Eve.

| Dawn | Day | Dusk |
| --- | --- | --- |
| ![The scene at dawn](docs/scene-dawn.jpg) | ![The scene by day](docs/scene-day.jpg) | ![The scene at dusk](docs/scene-dusk.jpg) |

Everything is in the snowflake menu in the menu bar: how hard it snows, the colors of the lights,
and what to show. Your own wallpaper isn't changed. Quit Tinsel and everything is back as it was.

## Easy on the battery

- The scene moves while you look at the desktop and settles into a still picture while you work.
  (Plugged in with no windows open, it keeps moving.)
  Resting, Tinsel uses about 0.1% of the processor. Moving takes noticeably more, most of it macOS
  redrawing the screen.
- It stops completely when windows cover the desktop, when the screen is locked or asleep, and in
  Low Power Mode.
- The parts behind the menu bar and the Dock hold still, because macOS has to blur their glass
  again whenever something behind it moves.

## Privacy

Tinsel asks for no permissions and never goes online. It reads where windows are and how big they
are, so snow can land on them, but not what's in them. It follows the pointer to swing the lights,
and never watches the keyboard.

## Install

You need a Mac with macOS 14 or later, Apple silicon or Intel. It was tested on macOS 26 with
Apple silicon.

### Download

1. Download **[Tinsel-Setup.pkg](https://github.com/maximotomilloso78-crypto/tinsel/releases/latest/download/Tinsel-Setup.pkg)**
   and double-click it.
2. macOS says it can't check the file, because Tinsel is a free project without a paid Apple
   developer account. Click **Done**, then open **System Settings → Privacy & Security**, scroll
   down and click **Open Anyway**. macOS may ask for your password or Touch ID to confirm.
   (On macOS 14, right-click the file and choose **Open** instead.)
3. Click through the installer. Tinsel opens by itself when it's done.

The installer needs no password of its own: it puts Tinsel in the Applications folder inside your
home folder, just for you.

### Build it yourself

With Apple's Command Line Tools (`xcode-select --install`):

```bash
git clone https://github.com/maximotomilloso78-crypto/tinsel.git
cd tinsel
./build.sh install
```

This builds the app on your Mac, copies it to Applications and opens it. `./build.sh setup` makes
the setup file, `./build.sh previews` draws the pictures above, and `./build.sh clean` removes the
build folder.

### Remove it

Choose **Quit Tinsel** from the snowflake menu, then drag Tinsel from Applications to the Trash. If
you used the setup file, that's the Applications folder inside your home folder.

## How it's made

Swift and AppKit, with no other libraries. The scenery is painted in code (`SceneArt.swift`), and
everything that moves is drawn with Metal (`SceneRenderer.swift`). There are no image or sound
files: even the bells are made in code (`Bells.swift`).

## License

[MIT](LICENSE)
