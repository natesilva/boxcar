# Tasks

## 1. Group actions

- [x] 1.1 Add `actions` to `GroupMembership`, with all actions as the default, and expose it on `ContainerGroup`. Update the doc comment of `ContainerGroupRef`, because a runtime does not control every group. Verify with tests in `ContainerGroupTests` for a group with the default actions and a group with no actions.
- [x] 1.2 Make `ContainerGroupMenu` show only the actions of the group, with a separator only before items that exist. Verify that the app builds and that a Docker Compose project still shows its folder item and all three project actions.

## 2. Apple Container grouping

- [x] 2.1 Decode `configuration.labels` in `AppleContainerOutput`, add the ordered list of label sets, and report a `GroupMembership` with no actions. Verify with tests in `AppleContainerRuntimeTests` for: each project label with its service label, a project label only, no supported labels, two project labels on one container, a service label of another set, and an `opossum.project` container.
- [x] 2.2 Report the working directory from the folder label of the selected label set. Verify with tests for: a `com.apple.container.compose` container with the folder label, the same container without it, and a `com.docker.compose` container that has folder labels, which the runtime ignores.
- [x] 2.3 Correct the doc comment of the group `perform` in `AppleContainerRuntime`, which says that the runtime reports no groups. Verify with a test that a group action throws and runs no command.

## 3. Integration

- [x] 3.1 Run `swift test` in `Packages/ContainerKit` and build the Boxcar scheme. Verify that both succeed.
- [x] 3.2 Start a two-service project with `container-compose up -d` and open the Boxcar menu. Verify the scenarios in `specs/compose-projects/spec.md` that apply to the project, then remove the test containers.
- [x] 3.3 Create test containers with `container run --label` that use the `com.apple.container.compose` labels, including the folder label. Verify in the Boxcar menu that the group shows the folder item and no project actions, then remove the test containers.

## Workflow follow-up

- The repository owner updates the Apple Container section of `README.md`, which says that Compose is not available.
