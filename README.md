# BG3 Access

[Русская версия](README.ru.md)

BG3 Access makes Baldur's Gate 3 playable for blind players. It speaks the game through your
screen reader: menus, character creation, dialogue, the world around you, fights, the
inventory, trade, the journal and the rest. You can play with the keyboard or with a
controller.

**[Download the newest version](https://github.com/blindadventurer/BG3Access/releases/latest)**:
`BG3Access-Setup.exe` sets everything up.

[All keys](docs/keys.md) ([po polsku](docs/keys.pl.md)) · [Report a problem](#reporting-a-problem) · [Thanks](#thanks)

The mod is a test release: a lot of the game works, but not everything has been played yet.
Act 1 has been played the most. Please tell us what does not work.

## What the mod does

- **Menus and screens.** The main menu, the settings (key bindings included), the Escape menu,
  save and load, the journal, the map with fast travel, the inventory and equipment, the
  character sheet, the spellbook, loot, pickpocketing, trade, camp and rest, rewards, level-up and respec,
  tutorials and notifications, and the game's first-start pages (licence, gamma) are read and
  can be used with arrows, Tab and Enter.
- **Character creation**: from the difficulty to the final confirmation, the guardian
  included. The mod says what is still unchosen.
- **Tooltips.** Space opens the tooltip of almost anything as a page you read line by line,
  and terms in it (Advantage, a spell, a condition) open their own explanation.
- **Dialogue and dice rolls.** Lines and replies are read as the game shows them, with skill,
  race and class tags, and the dice roll screen with its modifiers and bonuses.
- **Exploring the world.** An exploration cursor lets you look around without moving the
  party. A scanner lists what your character sees, nearest first, with direction and
  distance: characters, doors, containers, items, exits, traps and hazards, points of interest
  and unexplored places. Stereo sounds tell you about walls, slopes and objects around the
  cursor.
- **Walking.** The party walks to the cursor or to any object in the scanner along the
  game's own routes, ladders included. A walk stops on harm, a trap or a check, and says why.
- **Quests without spoilers.** The scanner's Quest targets list the places the game's map
  marks. A quest helper with four levels can lead you further, but it only names what you have
  already seen; it never tells what is to come.
- **Combat.** Turns, the combat log, your status and the turn order are read. U sums up who is
  around, in groups and where they stand, in a fight or out of one; Shift+U lists it line by line.
  An accessible action bar shows every action with its cost, range and why it cannot be used.
  When aiming you hear each target's hit chance and damage. Moving tells you the cost first.
- **Controller.** The mod follows the game's own controller interface on every screen, in the
  world and in fights, and adds button chords for the scanner and information.
- **Languages.** The mod speaks the language chosen in the game: English, Russian, German or Polish.
  Names and texts from the game stay as the game shows them.
- **Screen readers.** Speech goes through the Prism library to NVDA, JAWS, ZDSR and other
  screen readers.

## Requirements

- Windows 10 or 11, 64-bit.
- Baldur's Gate 3 from Steam or GOG, the current version of the game. The mod is tested with
  DirectX 11; Vulkan is not tested yet.
- A screen reader. The mod is played mostly with NVDA.
- Start the game once before installing, so that the game creates your player profile.

## Installing

1. Close Baldur's Gate 3.
2. Download `BG3Access-Setup.exe` from the
   [newest release](https://github.com/blindadventurer/BG3Access/releases/latest) and run it.
   It asks for administrator rights. It speaks Russian or English, by your Windows language.
3. Answer its questions. It finds the game by itself and downloads the newest version of the
   mod.
4. Start the game as you usually do (from Steam, GOG or the shortcut the installer made). The
   mod speaks from the first screen.

What the installer puts in place:

- Our build of the Script Extender with built-in speech, and its loader, in the game's `bin`
  folder, with the Script Extender's runtime log switched on.
- Windows crash dumps for the game (`bg3.exe` and `bg3_dx11.exe`), unless you have set them
  up yourself. They stay in `%LOCALAPPDATA%\CrashDumps` and go nowhere unless you send them.
- The game's edge panning switched off (Options, Game): with keyboard and mouse the game slides
  the camera toward a screen edge the mouse pointer rests on, and a pointer left in a corner
  carried the camera away from your character. Removing the mod switches it back on if it was on.
- The mod itself, switched on in the game's mod list.
- The game's actions on the mod's letter keys moved to Ctrl plus the same key; for example,
  the map becomes Ctrl+M (it asks first). The list is in [All keys](docs/keys.md#the-games-own-keys-that-move-to-ctrl).
- Larian's mod terms accepted, if they were not yet; without that the game loads no mods at all
  (it asks first and gives links to both documents).
- Steam: `--skip-launcher` in the game's launch options, because Larian's launcher cannot be
  read (it asks first). For other copies it offers a desktop shortcut "Baldur's Gate 3 (BG3
  Access)" that skips the launcher.

## Updating and removing

Run `BG3Access-Setup.exe` again, with the game closed. If the mod is installed, it offers to
update it, remove it or collect the logs for a bug report. When a newer installer has come
out, it first asks to update itself, and then goes on as the new one. Removing puts back
exactly what the installer changed: it keeps a record of every change in `install.txt` (see
the folder below). The accepted mod terms stay accepted, since other mods need them too.

## First steps

- In the main menu use the arrows, Tab, Enter, Space for tooltips and Escape to go back.
- In the world: Page Down and Page Up go through what is around you, I acts on the selected
  object, Backspace walks to the cursor, Delete walks to the object selected in the scanner,
  Z says where you are.
- Ctrl+Shift+M opens the mod settings (also the BG3Access tab of the game's Options, on the pad
  RB on its last tab): the navigation settings, the world keys, the pad's chords and an audio
  glossary of the mod's sounds; Ctrl+Shift+A
  gives the world keys back to the game and takes them again.
- In a fight: Tab opens the action bar, R says your status, Space ends the turn.

The full list, with the controller: [All keys](docs/keys.md).

## Known problems

- Not everything has been played through yet. Act 1 is tested the most; Acts 2 and 3 much less.
- Not read yet: the picture of the map itself (the scanner and the list of places stand in for
  it), the alchemy page of the character panel, the search box of the in-game mod manager.
- Typing the character's name in character creation may not work on some systems.
- On a controller there is no action bar page as on the keyboard (Tab). Spell slots, turning
  reactions on and off, fleeing and casting at a higher level are easier with the keyboard.
- Edge Panning (Options, Game) gets in the way with keyboard and mouse. With it on, the game
  slides the camera toward any screen edge the mouse pointer rests on. A pointer left in a corner
  carries the view tens of metres away from your character: you stop hearing their footsteps,
  and the mod keeps saying the camera is far away. The installer switches it off. If you switch it
  back on, keep the mouse pointer in the middle of the screen. F1 brings the camera back.
- The game does not save some settings on their own, Edge Panning among them: change one, and it
  is back as it was at the next start. Changing another setting as well, such as the music
  volume, makes the game save all of them.

## Reporting a problem

Open an issue on [GitHub](https://github.com/blindadventurer/BG3Access/issues) and tell us:

- what you did and what you heard (or did not hear);
- keyboard or controller, the game's language, Steam or GOG.

Then attach the logs. Run `BG3Access-Setup.exe` again and choose "Collect logs for a bug
report". It puts the game's, the Script Extender's and the mod's logs and crash dumps into one
zip in your Downloads folder, and shows it there: the last crashes with the games they ended,
and your last three games, so it still helps days later. The crash dumps are made small, and
the zip usually stays small enough for Discord. Attach that zip. The installer sends nothing
anywhere itself; the zip holds folder paths, and with them your Windows user name. The Script
Extender keeps only its newest crash dump, so collect soon after a crash if you can.

If the mod does not speak at all, or the installer fails, also download
`BG3Access-diagnostic.bat` from the same release and run it. It changes nothing; it writes
`BG3Access-diagnostic.txt` to your desktop. Attach that file.

The mod's own files and logs are in
`%LOCALAPPDATA%\Larian Studios\Baldur's Gate 3\Script Extender\A11y`. The installer's log is
`%TEMP%\BG3Access-setup.log`.

## Thanks

People who made this mod:

- **blindadventurer**: started the project, plays and tests every build, makes the releases.
- **Alexandr Epaneshnikov** ([alex19EP](https://github.com/alex19EP),
  [glos-access](https://github.com/glos-access)): the Script Extender fork with built-in
  speech and the screen layer the mod reads every menu with; the main menu, settings,
  character creation, dialogue, saves, the journal, the inventory, loot and keyboard combat.
  The combat and tooltip design comes from alex19EP's
  [Rogue Trader accessibility mod](https://github.com/alex19EP/WH40KRTAccess).
- **[JeanStiletto](https://github.com/JeanStiletto)**: the controller on every screen, in
  the world and in fights; the German translation; the game's own menu for scanner objects;
  character creation's name page and choices; many fixes after playtests.
- **[mojsior](https://github.com/mojsior)**: speech through ZDSR, and saying which character
  you now control.

Work this mod is built on:

- **Bradley Renshaw** ([bradjrenshaw](https://github.com/bradjrenshaw)), the author of
  [Wrath Access, now Darkvision](https://github.com/bradjrenshaw/darkvision-wotr), the
  accessibility mod for Pathfinder: Wrath of the Righteous. The exploration cursor, the
  scanner, the world key layout and the navigation sounds are an altered port of that mod,
  used under the zlib licence ([notice](THIRD-PARTY-NOTICES.md)).
- **[Ali-Bueno](https://github.com/Ali-Bueno)**, the author of
  [poe2-access](https://github.com/Ali-Bueno/poe2-access) and
  [d2r-access](https://github.com/Ali-Bueno/d2r-access): the wall radar that sounds only where
  the way opens or closes comes from those mods, and its whistle is used with Ali-Bueno's
  permission ([notice](THIRD-PARTY-NOTICES.md)).
- **[ahicks92](https://github.com/ahicks92)**, the author of
  [grimdark](https://github.com/ahicks92/grimdark), the accessibility mod for Grim Dawn: the
  radar's simulated walk and its wall checks follow it.
- **Ethin Probst** ([ethindp](https://github.com/ethindp)), the author of
  [Prism](https://github.com/ethindp/prism), the library that sends the mod's speech to your
  screen reader.
- **Norbyte**, the author of the
  [BG3 Script Extender](https://github.com/Norbyte/bg3se), which our fork is built from, and of
  [LSLib](https://github.com/Norbyte/lslib).
- **Mazzle**, the author of [MazzleLib](https://www.nexusmods.com/baldursgate3/mods/18231),
  [RangeFinder](https://www.nexusmods.com/baldursgate3/mods/18219) and Whispering Eye:
  - Whispering Eye: keeping the camera facing north, and the way the mod plays on a gamepad
    around that camera, follow it.
  - MazzleLib: its research and values are behind the mod's walking: how routes are found and
    walked to a point, the route search limit, the climb height of the game's own click routes,
    and its work on beacons and on finding nearby objects guided ours.
  - RangeFinder: its combat research guided ours, and the radar spreads its work over time as
    RangeFinder does.

And everyone who tests the mod and writes back: you shape it.

Baldur's Gate 3 is made by Larian Studios. This is a fan-made mod, not connected with Larian.

## For developers

Building, the project's layout, localization and how the game loads the mod:
[docs/development.md](docs/development.md).

## Licence

MIT, see [LICENSE](LICENSE). Third-party parts carry their own licences: Prism (MPL 2.0) and
the Wrath Access sounds and design (zlib), see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
