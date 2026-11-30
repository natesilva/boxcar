# Proposal

## Why

Apple Container assigns containers UUID-based IDs (e.g. `a1b2c3d4-e5f6-7890-abcd-ef1234567890`) when no explicit `--name` is given. These are long enough to overflow a typical menu item and convey no meaning to the user. There is also no quick way, in either Docker or Apple Container, to copy a container's name for use in a terminal command.

## What Changes

- Apple Container containers without an explicit name display only the first 8 characters of their UUID ID, followed by `…`, in the menu label.
- A "Copy Name" item is added to the submenu of every container (both runtimes). For Apple Container it copies the full UUID; for Docker it copies the human-readable container name.

## Capabilities

### New Capabilities

- `apple-container-short-id`: How Boxcar shortens and displays an Apple Container UUID in the menu.
- `copy-container-name`: The "Copy Name" item that copies a container's name to the clipboard.

### Modified Capabilities

## Impact

- `ContainerMenuContent.swift`: the title passed to `ContainerMenuItem` for Apple Container containers is truncated.
- `ContainerMenuItem` in `ContainerMenuContent.swift`: new "Copy Name" button added to the submenu.
- No model or runtime changes required.
