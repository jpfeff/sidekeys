# SideKeys

Maps a mouse's two side buttons to global keyboard shortcuts. Needs macOS 13 or later.

## Install

1. In Terminal, type `bash `, drag `build.sh` into the window, and press Return. If it asks for Apple's Command Line Tools, run `xcode-select --install`, then try again.
2. Give SideKeys permission in System Settings > Privacy & Security:
   - macOS 27.3 or later: System & App Protection Override. Choose the full override, not Choose Apps.
   - macOS 27.0 to 27.2: Device Control and Data Access
   - macOS 26 or earlier: Accessibility
3. Click the mouse icon in the menu bar. It should say "SideKeys is on".

## Use

Choose Settings from the menu and type a shortcut for each button, such as `cmd+c`, `ctrl+left` or `f13`. The starting shortcuts are `cmd+[` and `cmd+]` (back and forward in most apps). Leave a box blank for the button's normal behavior. Save applies your changes; Close discards anything unsaved.

- Modifiers: `cmd`, `ctrl`, `opt`, `shift`
- Named keys: `space`, `tab`, `return`, `escape`, `delete`, `forwarddelete`, `left`, `right`, `up`, `down`, `home`, `end`, `pageup`, `pagedown`, `f1` to `f20`
- Letters and symbols follow the US keyboard layout.

Holding a button holds the shortcut, but doesn't repeat it.

## If something is wrong

- **Buttons do nothing:** check that the menu says "SideKeys is on" and that Logi Options+ isn't running. If both are fine, your mouse may use different button numbers: change the 3 and 4 in the `buttons` list in `main.swift` and rebuild.
- **It stops working after a rebuild:** remove SideKeys from the permission list and add it again. macOS treats each build as a new app unless you sign it with a certificate.

## Uninstall

Turn off Start at Login, quit SideKeys, delete it from the Applications folder in your home folder, and remove it from the permission list.
