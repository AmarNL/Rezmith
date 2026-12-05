# Changelog

All notable changes to Rezmith are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [1.0.0] – 2026-12-05

First release.

### App
- Resource tree (type → name : language) with editor and binary (hex) views, back/forward history and drag & drop opening.
- Decompile and recompile (F5) dialogs, menus, string tables, accelerators, version info, message tables, toolbars and DLGINIT.
- Text resources (manifests, HTML, XML …) edited directly, with a choice of UTF-8, UTF-16 or ANSI encoding.
- Delphi DFM forms shown as text and compiled back to binary.
- WYSIWYG dialog designer: move, resize, align, insert controls, copy/paste, property sheets, grid snapping, undo and right-to-left layouts.
- WYSIWYG menu designer: edit captions, IDs, shortcuts and options; insert, move and delete items.
- Previews for bitmaps, icons, cursors, PNG/JPEG/GIF, animated cursors and AVI clips with a zoom slider; WAVE and MIDI playback.
- Replace Icon (⌘R): choose the icon or cursor group to replace, with previews; accepts `.ico`, `.cur` or any image.
- Edit Externally (⇧⌘E) / Edit Externally With… (⌥⇧⌘E): edit a resource in another app; every save is imported back.
- Add resources from image/binary files, from `.res`/`.rc`/`.exe`/`.dll` files (with a selection list) or from script templates.
- Delete, rename, replace and change language of single resources, whole types or all resources.
- Save a resource as `.ico .cur .bmp .png .bin .res .rc`, or a type group / all resources as `.res` or `.rc`.
- Find across resource names and decompiled text; find and replace inside the script editor.
- Preferences for editor font, syntax highlighting, word wrap, backups and designer grid.
- Help window, About window and an option to install the command-line tool.

### Command-line tool (`rezmith`)
- Switches `-open -save -resource -action -mask -log -script -help`, abbreviations included.
- Actions `add`, `addoverwrite`, `addskip`, `modify`, `delete`, `extract`, `compile` and `changelanguage(langID)`.
- Script files with `[FILENAMES]` and `[COMMANDS]` sections; compatible with Resource Hacker™ command lines and scripts.

### Core
- Reads and writes 32-bit and 64-bit PE files: rebuilds the resource section, keeps overlays, removes the invalidated Authenticode signature, updates the checksum and keeps an `_original` backup.
- Reads and writes `.res` files; detects packed executables and opens them read-only.
- Resource script compiler with preprocessor (`#include`, object- and function-like `#define`, `#undef`, `#if/#ifdef/#ifndef/#elif/#else`, `#pragma code_page`), expressions, escapes and string concatenation.
- Round-trip test harness (`rhtest`) and GitHub Actions build.

[1.0.0]: https://github.com/AmarNL/Rezmith/releases/tag/v1.0.0
