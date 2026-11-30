# Windows release

Tag the release `vX.Y.Z`, with each numeric part at most 65535. Always increase the version
from the previous release, especially before a future Microsoft Store submission.

The `windows-release` workflow runs three jobs:

- **portable** builds Verovio, runs the core tests, and publishes the unpackaged, self-contained x64 app.
  It uploads `PianoCoach-Windows-x64-v<version>.zip` and `SHA256SUMS-windows.txt` as a workflow artifact.
- **release** runs only for a tag push and creates or updates the GitHub Release with those files.
- **store** is skipped unless the repository variable `STORE_ENABLED` is `true`. MSIX packaging and
  Partner Center setup are separate work; do not enable it until those are ready.

To test without publishing a release, choose **Actions → windows-release → Run workflow**. The manual
version is `0.0.<run number>`; download the zip and checksum from that run's artifacts. The Store job
also requires the `store_package` input for a manual run.

The portable app is unsigned. Windows SmartScreen may warn on launch: choose **More info → Run anyway**
if you trust the download.
