# Design

## Context

Both features touch only the SwiftUI view layer (`ContainerMenuContent.swift`). No changes are needed to the model, the runtime protocols, or the CLI adapters.

Apple Container containers set `name = id` (a lowercased UUID such as `a1b2c3d4-e5f6-7890-abcd-ef1234567890`) when no `--name` flag is given. Explicit names satisfy `ManagedContainer.nameValid`, which requires `[a-zA-Z0-9][a-zA-Z0-9_.-]+` and a maximum of 63 characters — a UUID does not match this pattern because of its hyphens at positions 9, 14, 19, and 24. The view can detect a UUID by checking whether the string matches the UUID pattern rather than relying on runtime-specific knowledge.

## Goals / Non-Goals

**Goals**: Shorter menu labels for UUID-named Apple Container containers; a clipboard copy action for all containers.

**Non-Goals**: The CLI does not support short-ID prefix matching, so the shortened display is cosmetic only. No attempt is made to pass a short ID to `container start/stop`.

## Decisions

### UUID detection in the view layer

**Decision**: Detect a UUID by matching against a regex or by attempting `UUID(uuidString:)` on the container name.

`UUID(uuidString:)` is the most direct approach: it returns non-nil exactly when the string is a valid UUID. It requires no regex and handles both uppercase and lowercase (the CLI produces lowercase). An alternative is a regex such as `^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`; this is equivalent but adds a string to maintain. `UUID(uuidString:)` is preferred.

The truncated display string is `String(name.prefix(8)) + "…"`. The first 8 characters are the first UUID segment, which has 32 random bits and is the natural split point at the first hyphen.

### Placement of Copy Name

**Decision**: Place the "Copy Name" item in the same section as "View Logs…", immediately after it, before the port items.

```
  [image]
  [status]
  ─────────────
  View Logs…
  Copy Name     ← new
  ─────────────  (only if ports exist)
  [ports]
  ─────────────
  Start / Stop
```

This groups it with the other actions that reference the container by name or identity, rather than the action buttons. The pattern is already established by port copy items in `PortMenuItems`.

The value copied is `container.ref.containerID` for Apple Container (the full UUID) and `container.name` for Docker (the human-readable name). These coincide for Docker since `name = primaryName = containerID` is false — Docker's `containerID` is a 64-char hex string, while `name` is the human-readable name. Copying `container.name` for Docker and `container.ref.containerID` for Apple Container covers both cases correctly. Since there is no runtime type to switch on in the view, the simplest approach is to copy `container.name`, which is already set to the correct value for each runtime.

**Alternative considered**: a single "Copy ID" item that always copies `containerID`. Rejected because for Docker the containerID is a 64-char hex string that is not useful in ordinary terminal commands; the human-readable name is what users type.

## Risks / Trade-offs

- UUID detection via `UUID(uuidString:)` will not shorten a container that was named with an explicit UUID-shaped string. That is correct behavior per the spec: the user chose that name and it should be shown in full. In practice this case is unusual.
- The `…` character (U+2026) is used rather than three ASCII dots. This matches macOS UI conventions and reduces character count.

## Open Questions

None.
