# grokbot-linux Feature Map

This directory contains verification recipes for each major user-facing feature of the grokbot-linux update manager and build system.

## Feature Index

1. **[Version Detection](./version-detection.md)** - Detect the latest Grok Bot version from Cursor update feeds
2. **[Status Reporting](./status-reporting.md)** - Display current installation state and update candidate info
3. **[Diagnostics](./diagnostics.md)** - Comprehensive system checks and configuration validation
4. **[Update Checking](./update-checking.md)** - Check for new versions and prepare update packages
5. **[Build System](./build-system.md)** - Generate native packages (RPM, DEB, Arch) from upstream releases

## Testing Strategy

All features can be tested without:
- Root/sudo privileges (use isolated test directories)
- Downloading large upstream .deb files (use mocked version data)
- Installing actual packages (test build logic only)

Each feature document includes:
- User-visible behavior description
- How to reach the feature from the CLI
- Driving commands with real repo scripts
- Known gotchas and edge cases

## Auth/Privilege Notes

The update manager has **no application-level authentication**. Package installation commands (`install-ready`, `install-package`) require OS-level privilege escalation (pkexec/sudo), but all other features work unprivileged when using test directory overrides via environment variables.
