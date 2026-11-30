# Boxcar

**Boxcar** is a small Mac-native menu bar app that shows the current status of your Docker containers and native [Apple Containers](https://github.com/apple/container), and lets you stop and start them and tail their logs.

Boxcar works with any Docker runtime or with Apple Container. It’s especially useful alongside [Docker Desktop](https://www.docker.com/products/docker-desktop/), which does not show running containers in its menu bar icon, or with alternative runtimes that don’t have a menu bar widget, like [Colima](https://colima.run), [VMPal](https://vmpal.com), or Apple Container.

<img src="assets/screenshots/screenshot-1.webp" alt="Boxcar in action" width="700">

## Install

Download [the latest release](https://github.com/natesilva/boxcar/releases/latest), or use Homebrew:

```shell
brew install --cask natesilva/tap/boxcar
```

- The minimum supported macOS version is macOS 15 Sequoia.
- You must have the `docker` CLI command installed to work with Docker or Docker-compatible containers. [More information here](./docs/install-docker.md).

## It’s useful

Containers can be started and stopped, you can tail the logs on any of your containers, and you can open a web site if a container exposes one.

Docker Compose stacks are grouped together.

Boxcar recognizes installed Docker contexts, so if you have more than one Docker environment installed (say, [Colima](https://colima.run), [OrbStack](https://orbstack.dev/) and [VMPal](https://vmpal.com)), you can see all of them and which containers are running under which environment.

## Apple Container

Boxcar supports [Apple Container](https://github.com/apple/container), Apple’s open source tool for creating and running Linux containers on a Mac. A few Docker features are not available in Boxcar, because they aren’t available in Container:

- Compose (`docker compose`) is not available in Container.
- Status reporting is limited, so we can’t detect a crashed container. It will show as stopped.
- Container doesn’t directly support `restart`. Use `stop`, followed by `start` instead. We do not do this behind the scenes because there are cases like `--rm` where `restart` would work differently than Docker.

## Yep, AI

Boxcar was written by Claude, under my supervision (an experienced programmer). Making a good app with Claude’s help requires both programming knowledge and an understanding of Mac standards and conventions.

I don’t usually write Mac apps, but I’m a longtime—and picky—Mac user. That’s why this approach worked for me.

👋🏼 This `README.md` is written entirely by me, Nate, including the em-dashes.

## License

This app is free, and MIT-licensed.
