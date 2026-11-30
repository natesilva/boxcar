# apple-container-short-id Specification

## Purpose

Describes how Boxcar displays the identifier of an Apple Container container whose name is a generated UUID, so that the menu label is readable without losing the signal that it is truncated.

## Requirements

### Requirement: UUID ID is displayed in shortened form
When an Apple Container container's name is a generated UUID (matches the pattern `xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`), Boxcar SHALL display only the first 8 characters of the UUID followed by `…` as the menu label. The full ID SHALL NOT appear in the menu label.

#### Scenario: Generated UUID is shortened in the menu
- **WHEN** an Apple Container container has an ID of the form `a1b2c3d4-e5f6-7890-abcd-ef1234567890`
- **THEN** the menu label for that container reads `a1b2c3d4…`

#### Scenario: Explicit name is shown in full
- **WHEN** an Apple Container container was started with an explicit `--name`, so its ID is a plain name (e.g. `my-app`)
- **THEN** the menu label shows the full name without truncation or `…`
