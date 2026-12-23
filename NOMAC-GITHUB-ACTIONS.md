# Build on GitHub Actions (no local Mac)

The workflow `.github/workflows/nova-ios.yml` runs on a GitHub-hosted macOS 26 runner.

1. Upload/push the project to the repository's `main` branch.
2. Open GitHub → Actions → **Deeper — unsigned IPA**.
3. Choose **Run workflow**.
4. Wait for the run to finish. A successful run must show green checks for the model smoke test, Xcode build, and IPA packaging.
5. Download `Deeper-unsigned-IPA` from the run's Artifacts section.
6. Extract the IPA and sign it with ESign or Feather using your own profile.

The workflow downloads the pinned offline model during the build and bundles it into the keyboard extension. Runtime proofreading is offline and stays inside the keyboard.
