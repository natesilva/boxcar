# copy-container-name Specification

## Purpose

Provides a menu item that copies a container's name to the clipboard, so that a user can paste it directly into a terminal command without typing or selecting the name manually.

## Requirements

### Requirement: Each container submenu has a Copy Name item
Every container's submenu SHALL include a "Copy Name" item that writes the container's name to the system clipboard.

#### Scenario: Copy Name appears in the submenu
- **WHEN** a user opens a container's submenu
- **THEN** a "Copy Name" item is present

#### Scenario: Clicking Copy Name writes to the clipboard
- **WHEN** a user clicks "Copy Name"
- **THEN** the container's name is written to the system clipboard

### Requirement: The copied value is the name as the runtime knows it
For a Docker container, "Copy Name" SHALL copy the human-readable name (e.g. `fervent_darwin`). For an Apple Container container, "Copy Name" SHALL copy the full UUID ID (e.g. `a1b2c3d4-e5f6-7890-abcd-ef1234567890`), regardless of whether the menu label shows a shortened form.

#### Scenario: Docker container copies human-readable name
- **WHEN** a user clicks "Copy Name" on a Docker container named `fervent_darwin`
- **THEN** the clipboard contains `fervent_darwin`

#### Scenario: Apple Container container copies full UUID
- **WHEN** a user clicks "Copy Name" on an Apple Container container whose ID is `a1b2c3d4-e5f6-7890-abcd-ef1234567890`
- **THEN** the clipboard contains `a1b2c3d4-e5f6-7890-abcd-ef1234567890`
