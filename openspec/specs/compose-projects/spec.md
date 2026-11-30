# compose-projects Specification

## Purpose

Defines how Boxcar collects the containers of a Compose project into one menu group, and which items that group offers.

## Requirements

### Requirement: Apple Container project labels are recognized
Boxcar SHALL read the project name of an Apple Container container from the first of these labels that is present: `com.docker.compose.project`, `com.compose.project`, `com.apple.container.compose.project`, `opossum.project`, `mdocker.project`.

#### Scenario: Each supported project label
- **WHEN** an Apple Container container has one of the supported project labels with the value `shop`
- **THEN** the container is a member of the project `shop`

#### Scenario: Several project labels on one container
- **WHEN** a container has the label `com.docker.compose.project` with the value `shop` and the label `mdocker.project` with the value `store`
- **THEN** the container is a member of the project `shop`

#### Scenario: No supported project label
- **WHEN** an Apple Container container has none of the supported project labels
- **THEN** the container shows as an individual item with its container name

### Requirement: Apple Container containers are grouped by project name
Boxcar SHALL show the Apple Container containers that have the same project name as one group. The group name SHALL be the project name.

#### Scenario: Containers of one project
- **WHEN** two Apple Container containers are members of the project `shop`
- **THEN** the Apple Container section shows one group named `shop` that contains both containers

#### Scenario: Same project name from different label sets
- **WHEN** one container has `com.docker.compose.project` with the value `shop` and another has `com.compose.project` with the value `shop`
- **THEN** the Apple Container section shows one group named `shop` that contains both containers

### Requirement: Group members are named by service
Boxcar SHALL name a group member from the service label that matches its project label: `com.docker.compose.service`, `com.compose.service`, `com.apple.container.compose.service`, or `mdocker.service`. The label `opossum.project` has no matching service label. Without a matching service label, Boxcar SHALL use the container name.

#### Scenario: Container with a matching service label
- **WHEN** the container `shop-db` has the labels `com.compose.project` and `com.compose.service` with the service value `db`
- **THEN** the group shows the container as `db`

#### Scenario: Container without a service label
- **WHEN** the container `shop-db` has a project label and no service label
- **THEN** the group shows the container as `shop-db`

#### Scenario: Service label of another label set
- **WHEN** the container `shop-db` has the labels `com.docker.compose.project` and `mdocker.service`
- **THEN** the group shows the container as `shop-db`

#### Scenario: Container of an opossum project
- **WHEN** the container `db` has the label `opossum.project`
- **THEN** the group shows the container as `db`

### Requirement: Apple Container groups offer no project actions
Boxcar MUST NOT offer an action on a whole Apple Container group.

#### Scenario: Open an Apple Container group
- **WHEN** the user opens the submenu of an Apple Container group
- **THEN** the submenu lists the member containers
- **AND** it has no `Start All`, `Stop All`, or `Restart All` item
- **AND** it does not end with a separator

### Requirement: Apple Container groups show a recorded project folder
If a member's project name comes from `com.apple.container.compose.project`, and the member has the label `com.apple.container.compose.project.working-directory`, Boxcar SHALL show a project folder item for that folder. The item SHALL behave as it does for a Docker Compose project. Boxcar MUST NOT get the folder of an Apple Container group from other data.

#### Scenario: Folder label is present
- **WHEN** a member of an Apple Container group has both labels, and the folder label value is `/Users/example/shop`
- **THEN** the submenu has a project folder item for `/Users/example/shop`

#### Scenario: Folder label is absent
- **WHEN** no member of an Apple Container group has the folder label
- **THEN** the submenu has no item that shows a folder

#### Scenario: Folder label of another label set
- **WHEN** a container has `com.docker.compose.project` and `com.apple.container.compose.project.working-directory`
- **THEN** the container supplies no project folder

### Requirement: Grouped containers keep their own actions
A container in an Apple Container group SHALL offer the same items as an individual Apple Container container.

#### Scenario: Stop one member
- **WHEN** the user selects `Stop` on a running container in an Apple Container group
- **THEN** Boxcar stops only that container

#### Scenario: No restart item
- **WHEN** the user opens the submenu of a container in an Apple Container group
- **THEN** the submenu has `Start` and `Stop` items and no `Restart` item
