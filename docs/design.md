# Design

Plain white or black pages, large type and a picture of each computer. Color appears only in status dots, in destructive text and on the computers' own screens.

Sizes are in points on a 390 × 844 screen. On other sizes, keep the margins and let the content stretch. Vertical positions are measured from the top of the screen; use the safe area rather than fixed numbers.

## Colors

| Name | Light | Dark | Used for |
| --- | --- | --- | --- |
| Page | `#FFFFFF` | `#000000` | Background of every screen |
| Ink | `#000000` | `#FFFFFF` | Text, icons, fill of the main button |
| On ink | `#FFFFFF` | `#000000` | Text on the main button |
| Fill | `#F4F4F5` | `#1C1C1E` | Round buttons, text fields, command bubbles, key row |
| Card | `#F4F4F5` | gradient | Computer cards on Home |
| Secondary | `#6B6E74` | `#9A9DA4` | Status, values, hints |
| Card secondary | `#6B6E74` | `#B4B7BD` | Status text on a card |
| Summary secondary | `#85888E` | `#7C7F86` | Second line of the Home summary, large text only |
| Line | `#EDEDEF` | `#232326` | Dividers |
| Destructive | `#C4231C` | `#FF7B72` | "It's different" when fingerprints don't match |
| On | `#1E9E55` | `#34C06E` | Status dot |
| Busy | `#D97F00` | `#F2A33A` | Status dot |

In dark mode a card has a soft light behind the picture, so dark machines stay visible: an elliptical gradient from `#4A4C52` to `#232428`, centered 66 from the left edge at half height, with radii of 130 × 110.

There is no accent color, no glass and no wallpaper behind the interface.

## Type

San Francisco throughout, SF Mono for commands and fingerprints. Scale every size with Dynamic Type.

| Role | Size | Weight | Tracking |
| --- | --- | --- | --- |
| Home summary | 42, line height 1.06 | Semibold | -1.9 |
| Computer name on its page | 38 | Semibold | -1.5 |
| Title when adding a computer | 34 | Semibold | -1.4 |
| Confirmation title | 26 | Semibold | -0.9 |
| File or process name | 22 | Medium | -0.55 |
| Action in the power menu | 20 | Medium | -0.4 |
| Computer name on a card | 19 | Semibold | -0.5 |
| Title in a header | 18 | Semibold | -0.2 |
| Body, values, buttons | 17 | Regular, buttons semibold | 0 |
| Name under a picture | 16 | Medium | 0 |
| Status on a card, field labels | 15 | Regular | 0 |
| Label under a round button | 14 | Regular | 0 |
| Command | 14 mono | Medium | 0 |
| Terminal output | 13 mono, line height 1.6 | Regular | 0 |

## Shared parts

- **Margins:** 20 for headers, cards and bottom bars. 24 for text and rows.
- **Round button:** 46 across, Fill, 22 icon with a thin stroke.
- **Main button:** capsule, 56 to 58 high, Ink with On ink text. At most one per screen.
- **Second button:** the same capsule in Fill, 10 below the main one.
- **Header:** back button on the left, a 40 wide picture and the title in the center, one action on the right.
- **Bottom bar:** capsule, 56 high, 30 from the bottom, placeholder text inset by 22. Light: Page with a 1 pt outline at 7% black and a shadow at 8% black, 34 blur, 10 down. Dark: Fill with a 1 pt outline at 8% white.
- **Sheet:** 8 from the screen edges, corner radius 38, over a 45% black dim. Page color in light mode, Fill in dark mode.
- **Row:** 54 high for health, 66 for files and processes.
- **Status dot:** 8 across, 7 before the text. Filled for on and busy, a 1.5 outline for asleep.

Every touch target is at least 44 × 44. The status is always written out, never shown by color alone.

## Home

1. "Plugged In" on the left, search and add on the right.
2. The summary, 30 below: "5 computers on", then "1 asleep" in Summary secondary.
3. Main button, 26 below: "Continue on Mac mini". It opens the screen of the computer used last.
4. All computers in **one list**, 26 below, 8 apart.

A card is 100 high with corner radius 28. It holds the picture (100 wide, 14 from the left), then 14 of space, the name with the status 4 below it, and a chevron 20 from the right.

| State | Dot | Text | Right side |
| --- | --- | --- | --- |
| On | Green | "On", laptops add "battery 64%" | Chevron |
| Busy | Orange | "Busy" and why: "processor 92%" | Chevron |
| Asleep | Outline | "Asleep" | "Wake" button, 44 high, Page color |
| Waking | Outline | "Waking up" | "Wake" button |

Computers that are asleep come last in the same list. There is no separate section and no live preview.

## One computer

- Back and more buttons at the top.
- Picture, 244 wide, centered, starting 88 from the top.
- Name at 298, left aligned. Status dot and "On for 12 days" 6 below.
- Four actions at 394, spread across the width: Screen, Terminal, Files, Power. Each is a 64 circle with its label 8 below. Screen uses Ink, the others Fill.
- Rows from 508: Processor, Memory, Storage with their values in Secondary, then Processes with a chevron.
- Bottom bar: "Run on Mac mini" with a 44 round send button in Ink.

Power opens a sheet with Lock, Sleep, Restart and Shut down, 60 high each. Every one asks first, says what may go wrong and repeats its verb on the button.

## Live screen

- Header with a rotate button on the right.
- The computer's screen fills the full width from 130 down.
- The empty area below it is the trackpad. "Slide here to move the pointer" fades after the first touch.
- Two fingers scroll. The page follows them and glides on after a flick.
- Three fingers swipe between desktops (left and right), show every window (up) and the app's windows or the desktop (down). A light tap confirms it.
- Desktop row in Fill, 52 high, 100 from the bottom, for the same with one tap: search, previous desktop, Mission Control, next desktop, switch apps. Windows and Linux get their own names.
- While a Mac is locked, "Unlock" takes the place of the desktop row as the main button, and Keyboard becomes a second button. Sideways, an open lock replaces Mission Control.
- While the keyboard is open, the key row takes its place: esc, ctrl, opt, shift, cmd, tab and the arrows.
- At the bottom: Keyboard as the main button, then paste and switch display, 58 each, 10 apart.

Sideways, the computer's screen is centered on black. A vertical toolbar (`#1C1C1E`, corner radius 30, buttons of 50) sits on the right: leave, keyboard, paste, Mission Control, turn upright, more.

## Terminal

- Each command is a bubble on the right: Fill, corner radius 22, padding 11 × 17. Its output is plain text below, 26 before the next command.
- The header button switches to a normal full terminal.
- Suggested commands sit above the bottom bar as capsules, 44 high.

## Files and processes

- Rows from 128 with the name on the left and the size or processor use on the right. No dividers.
- Each file starts with a square of 44, corner radius 10: a small picture of its contents, or a symbol for its type on Fill. Folders are a solid folder in Ink.
- Tapping a process replaces its number with a "Quit" button.
- The bottom bar searches. Files has an upload button in the header.

## Adding a computer

The computer shows the code and the iPhone scans it. The first screen has to make that obvious.

1. **"Start on the computer you want to add":** a drawing of a computer with the code on its screen, three numbered steps, "Open the camera" and "Type an address instead".
2. **"Point your iPhone at the computer":** camera view, 440 high, corner radius 38, with white corner marks.
3. **"Enter the password for Studio PC":** one field, 58 high, corner radius 20. Say that the password is used once and then forgotten.
4. **Done:** the picture at 330 wide, the name at 40 and "Ready to use".

**A Mac found in iCloud** is a card like those on Home, with "Found in iCloud" as its status and an "Add" button like "Wake". On Home it comes after the list, 26 below, and holding it offers "Hide". When adding a computer it comes first, the title is "Add a computer", and the numbered steps follow under "Another computer".

**"Allow this iPhone on MacBook Air":** the check code in 34 medium mono on Fill, corner radius 28, and "Waiting for the Mac". "Done" follows by itself.

Typing an address asks for the address and user name, then shows the fingerprint in 27 pt mono, three groups per line, with "Same on both" and "It's different".

## Pictures of computers

They are in `PluggedIn/Assets.xcassets/Machines`, used as `Image("Machines/mac-mini")`. We made them for this app. They carry no logos and share its license.

| Asset | Shows | How to recognize it |
| --- | --- | --- |
| `mac-mini`, `mac-studio`, `mac-pro` | The desktop Macs | Model name |
| `macbook` | MacBook | Model name |
| `imac`, `imac-asleep` | iMac, with its screen on or off | Model name |
| `laptop` | Windows or Linux laptop | Chassis type |
| `desktop` | Windows or Linux tower | Chassis type |
| `mini-pc` | Small Windows or Linux desktop | Chassis type 35 or 36 |
| `raspberry-pi` | Raspberry Pi | `/proc/device-tree/model` starts with "Raspberry Pi" |
| `nas` | Network storage | Only the owner can choose it |
| `server` | Rack server | Chassis type |

Each is 1056 × 854 pixels with a transparent background, and the same file works in light and dark mode. Hide them from VoiceOver, because the name is always next to them.

## Choosing a picture

The owner can change a computer's picture. It opens as a full sheet from "Picture" in "Edit computer", or from a tap on the picture on the computer's page.

- A close button, then "Choose a picture" in 34 semibold, 24 below.
- **Automatic** comes first, as a card like those on Home: the picture that was found, "Automatic" and "Found: Mac mini". If nothing was found, the text is "Couldn't tell, so this is a guess".
- Below it, 10 apart, a grid of two columns with every kind. A cell is 164 high with corner radius 28, a Card background, a picture 138 wide and the name in 16 medium. In dark mode the soft light is centered behind the picture.
- The selected card has a 2.5 pt outline in Ink and a 26 round checkmark in its top right corner.
- A tap selects and saves at once. The sheet stays open, so the owner can compare.

Show all kinds for every system, because a Mac can run Linux and a server can run Windows. Kinds that fit the system come first. Choosing Automatic forgets the owner's choice.

Each cell is a button with the kind's name, and VoiceOver reads which one is selected.

## Icon and logo

A round socket with two slots, turned 45 degrees, in black and white only.

- **App icon:** `AppIcon`, with light, dark and tinted versions. iOS picks one to match the owner's Home Screen.
- **Logo:** `Image("Logo")`, a vector for light and dark. Next to the name, the logo is 60 high, with 18 of space and "Plugged In" in 50 semibold, tracking -2.25. Scale them together.

The shapes on a 1024 × 1024 grid, for drawing the logo in parts:

| Part | Position and size | Corner radius | Fill |
| --- | --- | --- | --- |
| Disc | Center 512, 512, 600 × 600 | 300 | Ink |
| Left slot | 398, 392, 76 × 240 | 38 | Page |
| Right slot | 550, 392, 76 × 240 | 38 | Page |

The slots are listed upright. Rotate both together by 45 degrees clockwise around 512, 512. The logo has no gradients, shadows or outlines. Always show the slots turned: upright, they look like a face.

## Splash

The socket appears, its slots turn like a lock, and you move through one of them into Home. It plays once when the app starts, not when it returns from the background.

The launch screen iOS shows first is a plain Page color, so the splash begins without a jump. The 1024 grid is drawn 210 wide and centered, with the middle of the disc 390 from the top on an 844 high phone. "Plugged In" is centered below, 30 semibold, tracking -1.2, with its top 499 from the top.

| Time | What moves | How |
| --- | --- | --- |
| 0 to 0.35 s | Disc with upright slots | Scales from 0 to 1, curve 0.2, 0.9, 0.2, 1 |
| 0.35 to 0.7 s | Slots | Turn 45 degrees clockwise and go slightly past before they settle, curve 0.3, 1.4, 0.4, 1 |
| 0.5 to 0.8 s | Name | Fades in and rises 8 |
| 1.1 to 1.2 s | Name | Fades out |
| 1.15 to 1.6 s | Logo | Scales from 1 to 76 around the middle of the upper left slot, at 458, 458 on the grid, curve 0.7, 0, 0.3, 1. The slot then fills the screen with Page |
| 1.45 to 1.8 s | Home | Fades in and scales from 0.96 to 1, curve 0.2, 0.9, 0.2, 1 |

- **Face ID:** the slots stay upright until the owner is confirmed, so the turn means "unlocked". The disc appears while Face ID runs, and the rest follows after it succeeds. If it fails, the slots stay upright, with the message and "Unlock" below the logo instead of the name.
- **Nothing of Home shows before the app is unlocked.** The splash never delays or replaces the lock.
- **Touch:** a tap skips to Home once the app is unlocked.
- **Drawing:** scale the shapes themselves, not a picture of them, so the edges stay sharp.
- **Reduce Motion:** the logo is shown with its slots turned, then fades into Home in 0.3 s.
- **VoiceOver:** the logo is read as "Plugged In", and focus moves to Home when the animation ends.
- **Start:** the animation waits until the app has finished loading, for at most half a second, so its beginning is never skipped.

## Mac app

One window, 440 wide with margins of 28, and the logo in the menu bar. It uses the same colors, type and buttons as the iPhone app.

- The logo at 44, then a title in 34 semibold and one or two sentences in Secondary.
- **Ready:** "Mac mini is ready", then Tailscale, Remote Login and Screen Sharing, each with a status dot. Whatever is off has a button that opens the right settings.
- **An iPhone asks:** the window opens by itself with nothing but the question, the check code and "Allow" and "Don't allow".
- Allowed iPhones are listed with their code and "Remove", because iOS calls every one of them "iPhone".

## Symbols

| Action | SF Symbol |
| --- | --- |
| Search, add, back, open, more, close | `magnifyingglass`, `plus`, `chevron.left`, `chevron.right`, `ellipsis`, `xmark` |
| Screen, terminal, files, power | `display`, `terminal`, `folder`, `power` |
| Keyboard, paste, switch display, rotate | `keyboard`, `doc.on.clipboard`, `rectangle.on.rectangle`, `rotate.right` |
| Lock, sleep, restart | `lock`, `moon`, `arrow.clockwise` |
| Send, full terminal | `arrow.up`, `arrow.up.left.and.arrow.down.right` |

## Built without a drawing

These follow the rest of the design and can still change:

- The login for a computer's screen, and the list of licenses that opens from the end of Home.
- The live screen's More menu, and more keys when the key row is slid sideways.
- Home without computers, and search results.
- A computer that can't be reached: the picture is dimmed, the actions stay, and the rows make way for the reason, "Try again" and, if the computer can be woken, "Wake".

Not drawn or built yet: browsing inside a folder. Drawn but not built yet: switching displays, which the screen engines can't do.

A computer's kind is read from the computer while pairing, and the owner can change it.

## System controls

The app's tint is `ink`, which is white in dark mode, and iOS writes white text on some tinted controls. Use `.small(.main)` instead of `.borderedProminent`, `.tint(.statusOn)` on switches, and `.tint(.red)` or `.tint(.gray)` on swipe buttons.
