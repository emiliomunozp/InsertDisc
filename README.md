<img src="icon.png" width="128" alt="">

# InsertDisc

**Opens 1990s CD-ROM games made with Macromedia Director on today's Macs and Windows PCs.**

[Español](README.es.md) · [Download](https://github.com/emiliomunozp/InsertDisc/releases)

<img src="screenshot.png" width="480" alt="InsertDisc's start window, drawn like an old Windows 3.1 program, with a pixelated CD and an Open button">

## What it is for

Many children's and educational CD-ROMs of the 90s were made with Macromedia Director. They were 16-bit programs for Windows 3.1 or classic Macs, and current computers can no longer run them.

InsertDisc reads the game's original files and plays them in a normal window: graphics, sound, animation, and the game logic written in Lingo, Director's scripting language. It is not an emulator or a virtual machine, and it needs no old Windows.

This is a non-profit project, made out of fondness for those games.

## How to use it

1. Open InsertDisc.
2. Click **Open…** and choose the game's original `.EXE`, in its folder or on its CD. You can also drag it onto the window.

That's it. If the game has no `.EXE`, choose its first `.DIR` or `.DXR` movie. To try the app without a game, open `DEMO.DIR`.

The apps are not signed with a paid certificate, so the first time you will see a warning:

- **Windows:** "More info" → "Run anyway". Unzip the whole folder and keep the files together.
- **macOS 13 or later:** open it once, then go to System Settings → Privacy & Security → "Open Anyway".

## No games here

This repository contains only original code and drawings. **It does not include graphics, sound, scripts or programs from any game, and it does not help you get them.** You need your own original copy.

## Which games work

| Game | Tested version | Status |
|---|---|---|
| *Ozzie's World* (*El Mundo de Ozzie*), Digital Impact | Spanish edition for Windows, Director 5 | Opens from its original `.EXE`. All 25 minigames can be completed in automated tests on macOS. Not yet played through by hand, and not yet tried on Windows |

It is the only game tested so far. Other **Director 5** games may open, but expect missing pieces: the engine implements what Ozzie needs. Director 3, 4, 6 and later, digital video, Xtras and custom palettes are not supported yet.

In *Ozzie's World*, **Shift + click** on an object opens its experiment or minigame, and the **space bar** skips the introductions.

## Building

macOS, with Xcode:

```bash
./build-mac.sh
```

Windows, with [Swift](https://www.swift.org/install/windows/) and Visual Studio:

```
cd windows && rc /fo app.res app.rc && cd ..
swift build -c release
```

- `Sources/DirectorCore`: the engine (file format, score, drawing, Lingo virtual machine), shared by both systems.
- `Sources/MacApp`, `Sources/WindowsApp`, `Sources/CWin32`: each system's window, sound and printing.
- `Sources/Pruebas`: runs a game without a window, on a simulated clock.
- `tools`: Python utilities to study the files and to build the demo.

The code was written with the help of Claude, by Anthropic. Comments are in Spanish.

## Rights

The code is released under the [MIT License](LICENSE), which covers only this repository.

*Ozzie's World*, its characters and its contents belong to their owners. Macromedia Director is a trademark of Adobe. This project is not affiliated with or endorsed by any of them.

If you hold rights to one of these games and want to discuss anything, please open an issue.
