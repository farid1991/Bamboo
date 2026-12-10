# Bamboo v1.2.0 (Theos, armv7, iOS 6+)

CBZ reader. Objective-C / UIKit, no third-party dependencies (zlib only).

This is a fork of [mcmayo7365/Bamboo](https://github.com/mcmayo7365/Bamboo) that adds iOS 6 support (iOS 6.0 and up, armv7). Thanks to mcmayo7365 for the original app.

Comics live in /var/mobile/Documents/Comics. Real folders there are series/folders in the app.

## Supported files
| Format | Notes |
|---|---|
| .cbz / .zip | Pages are JPEG, PNG, GIF, BMP or TIFF. No ZIP64 (over 4 GB) and no password-protected files. |
| .pdf | Each page is rendered as an image. Password-protected PDFs are not supported. |
| .epub | Image-based (comic) EPUBs only; pages are read in file-name order. Text books are not supported. |
| .cbt / .tar | Uncompressed tar only. |
| .cbr / .rar / .cb7 / .7z | Listed, but cannot be opened yet (they need a decompressor Bamboo does not include). Re-save as .cbz. If the file is really a ZIP with the wrong extension, it opens anyway. |

The format is detected from the file contents, not the extension.

## Library
- Grid (covers) or list view, also inside folders. Light/dark toggle (dark gray, not black). Accent colour #1a8d2d.
- + creates a folder and sets it to Comic (left to right) or Manga (right to left).
- Long-press anything: comic/manga type, move to folder, rename, reset progress, delete.
- A comic with no type of its own inherits its folder's type.

## Search
- Magnifier icon in the library bar. Searches names in the current folder and every folder below it (case-insensitive). Results can be long-pressed like normal items.

## Reader
- Tap the left/right 15% to turn pages, tap the middle for the bars, pinch to zoom.
- Status bar (clock, wifi, battery) is hidden while reading on iOS 7+. On iOS 6 it stays visible.
- Swipe down to go back to the library. Only a clearly vertical swipe counts, and it is off while zoomed in, so page-turn swipes and panning are unaffected.
- The Comic/Manga button in the bar changes that comic's type.

## iOS 6 notes
- Tested on an iPhone 5 running iOS 6.1.2. Other devices and iOS versions are expected to work but are not verified.
- Dialogs use UIAlertView / UIActionSheet (UIAlertController needs iOS 8). Creating a folder asks for the type first, then the name.
- Light mode uses the classic iOS 6 colours. The accent colour is the navigation bar colour, because iOS 6 tints the whole bar.
- Devices with 256 MB of RAM (iPhone 3GS, iPod touch 4th gen) may struggle with large PDFs or very large images.

## Build
GitHub Actions builds the .deb (see .github/workflows/build.yml).
