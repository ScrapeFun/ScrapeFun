# ScrapeFun 0.8.10

This Docker Server update checks that web upgrades retain the existing data directory and improves compatibility with Windows Docker Desktop bind mounts.

## Before updating

- If your deployment is still running the 0.8.8 updater, pause web installs and scheduled upgrades. Back up the original data and deployment configuration, then refresh the updater on the Docker host. With the default configuration, the old updater stops a direct web upgrade to 0.8.10 before replacing the server container. Use the host procedure for custom configuration sources and manually selected versions as well.
- If the 0.8.9 updater is running on Docker Desktop with a Windows drive mounted, refresh the updater on the host first. See the [Docker updater upgrade guide](https://github.com/ScrapeFun/ScrapeFun/blob/main/DOCKER_UPDATER_UPGRADE.en.md).
- If the setup wizard has already appeared, pause setup and keep the original data directory and backups. Confirm which database the running server is using first.
- The subsequent server update restarts the service and may briefly interrupt playback and background tasks.

## Fixes

- Web updates verify data mounts and the database before and after upgrading. If a previously configured server starts with an unconfigured database, the update fails and attempts recovery.
- Fixed update preparation for Windows drive bind mounts in Docker Desktop. Rollback also checks that the original data configuration is in use.
