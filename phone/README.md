# Local phone apps 0.3

This test fork of aaddrruuss/larp-phone-mod at 4406d43eea249800cb8f4a37fd61f701cab47ef3 uses its two 3D tiles, controller input and renderer. It replaces the running web apps with local screens. No network service or WebView2 is needed. The phone module and changes here are [GPL-3.0-only](LICENSE). See [attribution and modifications](../NOTICE.md). See the included modified sources and license. Build the bundled phone-source directory with cargo build --locked --release --no-default-features --features phone --lib --target x86_64-pc-windows-msvc.

## Install

Place club_phone.dll next to ViceHook.dll in mods. Set CLUB_PHONE=1 before launching, with native mods enabled. Use one phone renderer at a time. Leave CLUB_PHONE unset to disable this module. Check logs/club-phone.log under the runtime folder and mods/ViceHook.log for initialization. VODKA rendered the 0.3 app on Proton. Controller flows and other builds still need live checks.

Open the in-game phone and choose Fishing Club, or try F11 with the phone open. Switch tabs with left and right. Up and down select a species, A or Enter opens its detail, and up and down there cycle through species. B or Escape goes back. Catch Log shows the last ten fish. Controller support depends on the port forwarding input. Use the keyboard if needed.

## Create an app

Each of the two slots reads a text file from an individual ViceMenu script directory. The optional mods/phone-apps.txt contains one entry per line in slot order, with these defaults.

    Fishing Club|Club|phone.txt
    Catch Log|Club|logbook.txt

A first line of `#phone-apps 2` opts into the [versioned registry](../docs/phone/README.md#register-an-app) with app ids and an `actions` flag. Without it the file is read as above. club-phone.log lists the tiles and any rejected line. Use a printable ASCII title of 1–18 characters, a folder name and a .txt filename. Use letters, numbers, underscores or hyphens for the folder and filename stem. The icons are fixed for this prototype. Write the view with vh.write_file in your Lua mod. For example, with slot two set to Marina|Marina|view.txt in mods/phone-apps.txt, write this in mods/scripts/Marina/main.lua.

    vh.write_file("view.txt", "@Docks\n>North pier\n# HOURS\nOpen all day\n>South pier\nClosed\n@News\nRace on Saturday")

The host reads up to 16 KiB of UTF-8 once per second while open. Use @ for up to five tabs, > for list entries and # followed by a space for a highlighted label. Each tab holds either ten lines or a list of entries with eight detail lines each. A page without tabs displays as a single sheet. A >~ entry shows a locked row without a name. The Species tab accepts >Name|recency|bestOunces|count and sorts via X. Fields use unsigned decimal numbers. The Club/phone.txt view alone accepts action rows of the form !ticket action|caption. An empty action ID such as `!|Keep   /   Buy Shore licence` displays a disabled button and its reason. Cooler accepts three header lines and twelve inventory rows. Two separate presses send the short request to Club/action.txt. The phone sends each id once while the view still shows it. Lua matches only an outstanding action from the current view, rechecks requirements and replaces the ticket. Other apps remain read-only. Only the host build can grant actions in the Club folder. A v2 app with `actions=1` in its own folder writes only `<folder>/action.txt`. No arbitrary commands are accepted.

Focus is kept per tab by species name or button action, also after a refresh and when the phone is reopened in the same session. A held A or Enter never confirms.

## SDK

The registry, navigation and action rules in [sdk](sdk) are compiled into the DLL since P02. The invitation state machine is not wired in. See [docs/phone](../docs/phone/README.md) for rollback and the pending live checks.
