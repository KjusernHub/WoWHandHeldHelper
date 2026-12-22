# Handheld Helper

A small addon for **World of Warcraft: Forever** that fills a few gaps in Blizzard's built-in gamepad support on handheld PCs such as the Legion Go and ROG Ally.

It works alongside Blizzard's own gamepad mode. It does not replace it, it does not change your key bindings, and it is not a ConsolePort alternative. Everything keeps Blizzard's default UI look.

## Features

### Big chat
- A touch button that enlarges the chat and centers it on screen, so it is readable on a small display and stays above the on-screen keyboard.
- Large shortcut buttons for **Say, Party, Raid, Guild, Reply, General and Trade**.
- Your normal chat layout is restored when the chat closes (Escape, cancel or send).
- Uses Blizzard's own chat frame. No custom chat window.

### Radial rings
- Up to **5 rings**, each with up to **10 slots** around its own button. **Tap** the button to open the ring and tap a slot to use it (works reliably on touch screens), or hold, slide to a slot and let go with a mouse.
- Drag spells from the spellbook, items from your bags, mounts and macros onto a ring, or turn on the experimental **Add to ring** option for the gamepad item menu (Y on a bag item).
- Uses the art of Blizzard's own gamepad radial wheel when the game has it (can be turned off), with a highlight that follows the pointer.
- Pick an icon for each ring, set its button size (40 to 112, default 64) and ring size (70% to 150%), and drag its button anywhere in edit mode.
- Big, easy-to-read cooldown numbers and item counts.
- Built on Blizzard's secure action buttons, so the rings work in combat. They can only be edited out of combat.
- Ring contents are saved per character.

### Touch tooltips
- A **?** button turns on a tooltip mode: hold anything (action bar, buffs, spellbook, bag items) to see a large tooltip without using it. Tap **?** or press Escape to turn it off.

### Map
- **+** and **-** zoom buttons on the world map, with one-finger dragging while zoomed in.

## Commands

| Command | What it does |
| --- | --- |
| `/hh` | Toggle big chat |
| `/hh settings` | Open settings (rings, names, icons, button and ring size). Also under Options > AddOns |
| `/hh edit [n]` | Edit ring n (or right-click a ring button) |
| `/hh addring` | Add another ring |
| `/hh clearring [n]` | Empty ring n |
| `/hh tips` | Toggle touch tooltips |
| `/hh move` | Move all buttons (same as Settings > Move buttons) |
| `/hh reset` | Reset button positions |
| `/hh help` | List commands |

Optional key bindings are available under **Key Bindings > Handheld Helper**. The addon never sets bindings for you.

## Known limitations
- Rings are made for touch and mouse. Selecting slots with the gamepad stick alone is not supported.
- WoW has no touch API for addons: Windows turns taps into mouse clicks, but a fast swipe may become scrolling, so the rings use tap, tap.
- Two-finger pinch zoom on the map only works if Windows turns it into Ctrl+scroll; the +/- buttons always work.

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
