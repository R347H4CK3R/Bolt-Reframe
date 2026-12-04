# Detached synthetic vault Simulator gate

On an approved disposable macOS runner with Xcode, XcodeGen, Python and an iOS 26 Simulator runtime already installed, run:

```sh
bash Tests/HostVault/SimulatorQA/run.sh Tests/HostVault com.apple.CoreSimulator.SimDeviceType.iPhone-16-Plus com.apple.CoreSimulator.SimRuntime.iOS-26-0
```

The exact two fixture files are checked by Git blob identity against c4638f39009114e5624325cbb43219156feff840. The generated project contains no other Bolt input and uses no Apple account, certificates, profiles, downloads, device deployment, or artifact upload. A fresh simulator is created and cleaned up; never pass an attached device. The synthetic prefix BOLTVAULTQ is local to Simulator QA, not a real signing team.

The script will refuse to run if Xcode doesn't make the exact QA-only effective entitlements available via codesign, if the runner needs different signing, or if xcresult cannot establish exactly one positive native result. It intentionally does not accept build artifacts, mock providers, skips, or a missing entitlement as a pass. Simulator metadata and native API behavior don't prove physical iPhone lock protection. XcodeGen wiring and the ad-hoc simulator policy are test hypotheses until the exact test completes.

Parser fixtures only: `(cd Tests/HostVault/SimulatorQA && PYTHONDONTWRITEBYTECODE=1 python3 -m unittest -v test_validate.py)`.
