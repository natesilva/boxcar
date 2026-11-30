# Tasks

## 1. Short display name for UUID-named Apple Container containers

- [x] 1.1 Add a `shortTitle` computed property or free function that returns `String(name.prefix(8)) + "…"` when `UUID(uuidString: name)` succeeds, and `name` otherwise. Verify with a unit test covering a UUID input, a plain-name input, and an explicit UUID-shaped name.
- [x] 1.2 Use `shortTitle` as the `title` argument when constructing `ContainerMenuItem` for Apple Container containers in `ContainerMenuContent`. Verify by running the app against a live Apple Container instance with a UUID-named container and confirming the menu label shows 8 chars followed by `…`.

## 2. Copy Name menu item

- [x] 2.1 Add a "Copy Name" button to `ContainerMenuItem`'s submenu, after the status text and before the first `Divider`. The button copies `container.name` to `NSPasteboard.general`. Verify by opening the submenu for a Docker container and an Apple Container container and confirming the clipboard receives the correct value in each case.
- [x] 2.2 Add a localized string for "Copy Name" with a matching comment. Verify the string key appears in the strings catalog or `.strings` file.

## Workflow follow-up

- Archive the change after review.
