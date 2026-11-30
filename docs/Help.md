# Umbral Help

Umbral installs and runs Windows 11 for ARM on an Apple Silicon Mac. It is designed so a blind person can do everything independently with VoiceOver and, inside Windows, with Narrator, NVDA or JAWS. Use VO-Command-H to move between headings.

## Before you start

You need an Apple silicon Mac (M1 or later), macOS 13 Ventura or later and at least 50 GB free (about 60 GB if Umbral downloads Windows). In System Settings, Keyboard, turn on "Use F1, F2, etc. keys as standard function keys". If Windows doesn't receive a key combination, macOS is probably using it.

## Creating a Windows 11 machine

Press Command-N. The assistant has four steps; Return goes forward, Escape cancels and Command-Left Bracket goes back.

1. Windows source: download from Microsoft (choose the language) or use an ARM64 ISO you already have.
2. Windows account: machine name, Windows user name, password, computer name, screen reader (Narrator or NVDA) and edition.
3. Resources: recommended or custom cores, memory and disk.
4. Summary: press "Create and install".

## During installation

Installation is automatic. Windows restarts several times and stays silent; Umbral announces each restart and the progress. When finished, Windows signs in once, turns on Narrator, installs network drivers and, if chosen, NVDA. Umbral announces "Windows is ready".

## Using Windows: the keyboard

Command-Return shows the Windows window. Control-Command-E sends the keyboard to Windows; Control-Command-Escape returns it to the Mac. Turn VoiceOver off with Command-F5 while working in Windows. Inside Windows, Command is the Windows key, Option is Alt and Caps Lock works as Insert (the screen reader key). Control-Command-Return toggles Narrator.

## Machine menu

Start (Command-R), Show Windows (Command-Return), Pause (Option-Command-P), Shut down (Option-Command-Period), Force shut down (Shift-Option-Command-Period), Restart (Option-Command-R), Send Control-Alt-Delete (Option-Command-Delete), Toggle Narrator (Option-Command-N), Type clipboard (Option-Command-V), Read status (Option-Command-I), exchange disk, USB devices, snapshots and settings.

## Clipboard and files

Text clipboard is shared both ways once Windows is installed. To move files, create the exchange disk: it is attached either to Windows (USB drive INTERCAMBIO) or to the Mac (Finder), never both.

## Sending files

From the Machine menu, “Send files to Windows…” (Option-Command-A), or drag files onto the Windows window: they arrive on the Windows Desktop, in the From Mac folder. In Windows, use “Send to > Mac (Umbral)” (under “Show more options”) to send files to the Mac’s Downloads folder; “Mac and open it (Umbral)” also opens them on the Mac.

## Reading the screen, installing programs and system shortcuts

“Read the Windows screen” (Option-Command-L, or Control-Command-L while the keyboard is in Windows) reads aloud the text on the Windows screen using macOS text recognition. “Install a program in Windows…” sends an installer from the Mac (for example JAWS) and opens it in Windows. With the Accessibility permission, Command-Tab, Control with arrows and the F keys (without Fn) also go to Windows while the keyboard is captured.

## Links

In Windows, copy a link and press Control-Alt-Shift-M to open it in the Mac’s browser.

## Windows apps and printing

“Open Windows app…” (Option-Command-O) lists the Windows Start menu apps; type to search and press Return to open one in Windows. In Windows, “Send to > Mac printer (Umbral)” prints a document on the Mac’s default printer.

## Undo mode and automatic start

In the machine settings, Startup section: “Start this machine when Umbral opens” and “Undo mode”, which discards every change when Windows shuts down. In Umbral’s settings you can open Umbral when you log in to the Mac. Windows’ clock is synchronised after a pause and when the Mac wakes.

## Snapshots and backups

Snapshots save the Windows disk state and are taken with the machine shut down. The File menu exports and imports ZIP backups, clones, shows in Finder and deletes machines.

## If something goes wrong

Option-Command-I reads the status. Help, Save diagnostics creates a ZIP with logs (no passwords or disks). If Windows hangs: Control-Command-Escape to get the keyboard back, then Force shut down.

## Privacy

Umbral collects no data and never logs keystrokes. It only connects to Microsoft and Fedora to download Windows and drivers and, if enabled, to GitHub to check for updates.
