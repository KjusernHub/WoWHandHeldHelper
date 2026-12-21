# Handheld Helper

A small addon for **World of Warcraft: Forever** that fills a few gaps in Blizzard's built-in gamepad support on handheld PCs such as the Legion Go and ROG Ally.

It works alongside Blizzard's own gamepad mode. It does not replace it, it does not change your key bindings, and it is not a ConsolePort alternative. Everything keeps Blizzard's default UI look.

## Features

### Big chat
- A touch button that enlarges the chat and centers it on screen, so it is readable on a small display and stays above the on-screen keyboard.
- Large shortcut buttons for **Say, Party, Raid, Guild, Reply, General and Trade**.
- Your normal chat layout is restored when the chat closes (Escape, cancel or send).
- Uses Blizzard's own chat frame. No custom chat window.

### Radial ring
- Up to **10 slots** around a single button. Hold the button, move your finger or pointer to a slot and let go to use it.
- Drag spells from the spellbook, items from your bags, mounts and macros onto the ring.
- Big, easy-to-read cooldown numbers and item counts.
- Built on Blizzard's secure action buttons, so it works in combat. The ring can only be edited out of combat.
- Ring contents are saved per character.

## Commands

| Command | What it does |
| --- | --- |
| `/hh` | Toggle big chat |
| `/hh edit` | Edit the radial ring (or right-click the ring button) |
| `/hh unlock` / `/hh lock` | Move the buttons |
| `/hh reset` | Reset button positions |
| `/hh clearring` | Empty the ring |
| `/hh help` | List commands |

Optional key bindings are available under **Key Bindings > Handheld Helper**. The addon never sets bindings for you.

## Known limitations
- Picking a ring slot uses the pointer or touch position. Selecting slots with the gamepad stick alone is not supported yet.

## Installation
Install with the CurseForge app, or download the zip and extract the `HandheldHelper` folder into the `Interface/AddOns/` folder of your WoW Forever client.

## Bugs and feedback
Please open an issue on GitHub. Lua errors from [BugSack](https://www.curseforge.com/wow/addons/bugsack) are very helpful.

## About
Handheld Helper is developed with AI assistance (Anthropic's Claude) and tested in game by the author.

## Releasing (for maintainers)
Pushing a tag such as `v0.3.0` runs the GitHub Actions workflow, which packages the addon with [BigWigsMods/packager](https://github.com/BigWigsMods/packager) and uploads it to CurseForge and to a GitHub release. It needs:
- Repository variable `CURSEFORGE_PROJECT_ID` (the numeric project ID from CurseForge)
- Repository secret `CF_API_KEY` (a CurseForge API token)

Remember to bump `## Version:` in `HandheldHelper.toc` before tagging.
