<div align="center">
  <img src="MorrowIcon.png" alt="Morrow icon: an open book under a rising sun" width="112">

  # Morrow

  **A beautiful little home for your Markdown.**

  Open a `.md` file, settle into a clean reading view, and make changes whenever inspiration strikes.

  [Download for macOS](https://github.com/erwinbierens/Morrow/releases/tag/v0.4.0) · [Explore the source](https://github.com/erwinbierens/Morrow)
</div>

---

## Read, write, keep moving

| | |
| --- | --- |
| 📖 **Enjoy the reading** | Turn plain Markdown into a spacious page with light and dark modes. |
| ✍️ **Edit with confidence** | Write in a split view while the preview updates beside you. Save in place or save a copy. |
| ☑️ **Make progress visible** | Click task checkboxes in the preview to update the Markdown source. |
| 📋 **Take it anywhere** | Copy rendered text or the full source, and preview Markdown from your clipboard. |
| 🔄 **Stay current** | Check for a new GitHub release from inside Morrow. |
| 🧭 **Find your way** | Search with ⌘F and jump between headings in the outline. |
| 🖼️ **Keep images nearby** | Show images stored beside your Markdown file and open relative links. |
| 🗂️ **Return quickly** | Open recent files or drop a Markdown file onto the window. |
| 📄 **Share a polished page** | Export the rendered document as a PDF. |
| ✨ **Read GitHub Markdown** | Tables, strikethrough, and automatic links render cleanly. |
| 💻 **Make code readable** | Colored code blocks include a one-click copy control. |
| 🕰️ **Go back in time** | Restore an earlier version of a file from local history. |
| 🎛️ **Make it yours** | Adjust text size, line spacing, and page width, or enter focus mode. |

## Get started

1. Download **Morrow.pkg** from the [latest release](https://github.com/erwinbierens/Morrow/releases).
2. Run the installer, then open **Morrow** from Applications.
3. Choose **Open File** or press **⌘O** to open a Markdown file.

The installer is signed with Developer ID and notarized by Apple. If you downloaded an older unsigned preview, use the new installer instead.

Need a quick look at some text? **Paste Markdown** (⌘⇧V) opens a preview of what's on your clipboard. To change a document, choose **Edit**; the source and preview appear side by side.

### Everyday shortcuts

| Action | Shortcut |
| --- | --- |
| New document | ⌘N |
| Open file | ⌘O |
| Find in document | ⌘F |
| Focus mode | ⌘⇧F |
| Save | ⌘S |
| Save as | ⌘⇧S |
| Reload open file | ⌘R |
| Paste Markdown | ⌘⇧V |
| Copy source | ⌘⇧C |

Select rendered text and press **⌘C** to copy what you see. The moon button switches between light and dark mode.

The top bar groups file, view, and reading controls. Hover over an icon to see its action; the **More** control holds export, version history, reload, and copy-source actions.

### Read and share

Choose **Outline** to navigate long documents by heading. Relative Markdown links open in Morrow, and local images such as `![Sketch](images/sketch.png)` display beside your text. You can open a `.md` file by dropping it onto the window or return to it through **File → Open Recent**. Choose **File → Export as PDF…** to share the current rendered page.

Morrow automatically saves edits to an existing file after a short pause. If another app changes that file while you have unsaved edits, Morrow stops autosaving and offers **Reload from Disk** or **Save a Copy…**. New and pasted documents still need a filename before Morrow can save them.

### Code, history, and reading comfort

Morrow renders GitHub-style tables, strikethrough, and plain URLs. Fenced code blocks get colors and a **Copy code** control. Choose **File → Version History…** to inspect and restore earlier text; Morrow keeps up to 30 snapshots per file locally on your Mac. Choose **Morrow → Settings…** or the text-size control to adjust font size, line spacing, and page width. Focus mode hides editing controls for a quieter reading view.

### Check things off

```md
- [ ] Draft the idea
- [x] Make a start
- [*] Keep the momentum
```

Morrow displays all three as interactive tasks; `[*]` is read as checked. Click a checkbox to change its marker in the Markdown source, then save the file to keep the change.

## Updates

Morrow looks for a newer GitHub release when it opens. You can also choose **Morrow → Check for Updates…** to check manually. When a newer version is available, Morrow downloads `Morrow.pkg`, checks it against the SHA-256 digest published by GitHub, and opens the macOS installer for you to finish the update.

## Build from source

Morrow is written in **SwiftUI** and renders Markdown with macOS's **cmark-gfm** library. Install Xcode Command Line Tools, then run:

```sh
zsh build.sh
zsh package.sh
```

The included installer was built for Apple Silicon and tested on macOS 27.2. Morrow supports CommonMark plus GitHub-style tables, strikethrough, automatic links, and interactive task lists. `build.sh` creates a local test build; `release.sh` creates the signed, notarized installer.

### Signed releases

For future releases, install both **Developer ID Application** and **Developer ID Installer** certificates in your macOS keychain and create a `notarytool` keychain profile. Set `MORROW_APP_IDENTITY`, `MORROW_INSTALLER_IDENTITY`, and `MORROW_NOTARY_PROFILE` to their names, then run `zsh release.sh`. The script signs the app and package, submits the package to Apple for notarization, staples the ticket, checks Gatekeeper acceptance, and prints the package checksum. Upload the resulting `Morrow.pkg` to a new GitHub release.

See [Apple's notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) for certificate and profile setup. The v0.4.0 release was accepted by Apple's notary service and passed Gatekeeper's installer check.

---

Made with care at [Studio Sjas Patat](https://sjaspatat.com).
