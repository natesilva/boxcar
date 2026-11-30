# Design

## Context

See `proposal.md` for the motivation.

- `ContainerSection.items` already groups containers that report a `GroupMembership`. `AppleContainerRuntime` reports none.
- `ContainerGroupMenu` shows all `ContainerAction` cases for every group. It has no way to know that a runtime cannot act on a group. `ContainerInfo.actions` already solves the same problem for single containers.
- Apple Container has no Compose support. Third-party tools create ordinary containers and add labels to them.

Test results from 2026-11-30, with `container` 1.7.1 and Mcrich23/Container-Compose 1.3.0, with no DNS domain registered for the project:

- Each container had only the labels `com.docker.compose.project` and `com.docker.compose.service`.
- After `container stop` and `container start`, in either order, a container had a new IP address, and the service names were gone from `/etc/hosts`.
- `container-compose down` and then `up` restored name resolution.

Labels that other tools set on containers, read from the source on each default branch on 2026-11-30. These tools were not run.

| Tool (commit) | Project label | Service label | Folder label |
|---|---|---|---|
| urjitbhatia/fruitbox (`bf3298e`) | `com.docker.compose.project` | `com.docker.compose.service` | None. The source defines `com.docker.compose.project.working_dir` but does not set it. |
| andrew-waters/compose (`c8f5ccc`) | `com.compose.project` | `com.compose.service` | None |
| stephenlclarke/container-compose (`86aeae0`) | `com.apple.container.compose.project` | `com.apple.container.compose.service` | `com.apple.container.compose.project.working-directory` |
| suruseas/opossum (`9f9edfa`) | `opossum.project` | None. `opossum.service` is set on builds only. | None |
| ddalcu/mdocker (`ad9a9d0`) | `mdocker.project` | `mdocker.service` | None |

## Goals / Non-Goals

**Goals:**

- Describe each supported label set as data, without logic for one specific tool.
- Offer only operations that Apple Container supports itself.

**Non-Goals:**

- Do work that a user of the `container` CLI would also have to do, such as repairing name resolution.

## Decisions

### One ordered list of label sets

`AppleContainerRuntime` has one list of label sets. Each entry has a project label, an optional service label, and an optional folder label. The runtime reads `configuration.labels` and uses the first entry whose project label is present. The service name and the folder come only from that entry, so the runtime never mixes the data of two tools. The `com.docker.compose` entry is first, because several tools use it.

To support another tool, add one entry to the list.

Alternative: read only the `com.docker.compose` labels. Rejected, because the projects of four checked tools would stay ungrouped, and one list entry per tool adds little coupling.

The Docker runtime keeps its own label strings, because it parses a different output format. `ContainerCore` stays free of Compose label names.

### No project actions

Alternative: run `container start` or `container stop` on each member. Rejected for these reasons:

- Apple Container does not support Compose projects.
- The labels do not contain `depends_on`, so Boxcar cannot order the containers.
- A `Start All` item suggests that the project will work afterward, and the test shows that it can fail.

### Folder only from a recorded label

Only the `com.apple.container.compose` entry has a folder label. The existing project folder menu item shows it.

- The `com.docker.compose` entry has no folder label. None of the checked tools sets `com.docker.compose.project.working_dir` on an Apple Container container without a change. Socktainer renames it to `com.docker.compose.project.working-dir`, and reading that name would tie Boxcar to one tool.
- Bind mount sources can point to any folder, so they do not identify the project folder.

### A group states its actions

`GroupMembership` gets an `actions` property, in the same way that `ContainerInfo` has one. The default is `ContainerAction.allCases`, so the Docker runtime does not change. The Apple Container runtime sets an empty list. `ContainerGroup` exposes the actions of its members, and `ContainerGroupMenu` shows only those.

Alternatives:

- A capability property on `ContainerRuntime`. Rejected, because the store would need a new path to give it to the menu.
- A test of the runtime ID in the menu. Rejected, because it couples `ContainerUI` to one runtime.

`AppleContainerRuntime.perform(_:on:)` for a group continues to throw `featureUnsupported`.

## Risks / Trade-offs

- [Service names can fail after a user stops and starts a member] → Accepted. The `container` CLI behaves the same way, and Boxcar already offers `Start` and `Stop` for each container.
- [A tool changes its label names, or uses a set that is not in the list] → Accepted. The containers show as individual items, as they do now.
- [Two tools create projects with the same name] → Accepted. The containers show in one group. Boxcar offers no project actions there, so no operation affects the wrong containers.
- [opossum containers show a long dotted name when a DNS domain is configured] → Accepted. Boxcar does not parse container names.
- [Socktainer containers show as a group in the Apple Container section and in the Docker section] → Accepted. The containers already show in both sections. Only the Docker group offers project actions.
- [A service with several containers shows the same member name more than once] → Accepted. Docker Compose projects behave the same way now.
