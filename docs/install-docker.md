# Install the docker command

Boxcar uses the `docker` command to show and control your containers. Docker Desktop, OrbStack, and Rancher Desktop include this command. If you use a different Docker-compatible engine, such as Colima, Podman, or VMPal, install the command with [Homebrew](https://brew.sh):

```sh
brew install docker docker-compose
```

You do not need to restart Boxcar.

> [!NOTE]
> This installs only the `docker` CLI command, which is used by Docker-compatible container engines. It does not install Docker Desktop or any other container engine.

## Optional: use Docker in Terminal

Boxcar works without these steps, but most developers will want them set up.

If you build images, also install Buildx:

```sh
brew install docker-buildx
```

To use Buildx and `docker compose` on a Mac with Apple silicon, add the `cliPluginsExtraDirs` entry to `~/.docker/config.json`:

```json
{
  "cliPluginsExtraDirs": ["/opt/homebrew/lib/docker/cli-plugins"]
}
```
