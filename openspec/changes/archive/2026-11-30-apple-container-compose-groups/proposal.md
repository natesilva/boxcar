# Proposal

## Why

Boxcar groups the containers of a Docker Compose project, but it shows the containers of an Apple Container Compose project as unrelated items. Third-party Compose tools for Apple Container label their containers, so Boxcar can group them.

## What Changes

- Boxcar groups Apple Container containers that have a supported Compose project label. It names each member from the matching service label.
- Boxcar supports the label sets of these tools:
  - Tools that use the `com.docker.compose` labels, such as Mcrich23/Container-Compose, Simplifi-ED/compose, Socktainer, and urjitbhatia/fruitbox.
  - andrew-waters/compose.
  - stephenlclarke/container-compose.
  - suruseas/opossum.
  - ddalcu/mdocker.
- An Apple Container project submenu has no `Start All`, `Stop All`, or `Restart All` item, because Apple Container does not support Compose projects.
- An Apple Container project submenu has a project folder item only if the containers have the folder label of stephenlclarke/container-compose.
- Each container keeps its `Start` and `Stop` items.
- Docker Compose projects do not change.

Out of scope:

- Label sets that are not in the list above.
- Running a Compose tool, or reading a Compose file.
- Repair of service name resolution after a container starts again.
- Removal of duplicate containers when Socktainer shows Apple Container containers in a Docker context.
- Changes to `README.md`. The repository owner writes that file by hand.

## Capabilities

### New Capabilities

- `compose-projects`: How Boxcar groups the containers of a Compose project, and which project items the group offers.

### Modified Capabilities

None.

## Impact

- `ContainerCore`: a group states which project actions it offers.
- `ContainerUI`: the group submenu shows only the offered actions.
- `AppleContainerRuntime`: the runtime reads container labels and reports group membership.
- `DockerRuntime`: no behavior change.
- No new dependency. Boxcar does not require a Compose tool.
