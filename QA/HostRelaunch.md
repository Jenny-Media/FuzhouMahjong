# Host relaunch across two simulator processes

This opt-in check exercises #61 for Board Games and Card Games. It uses
app-hosted unit tests, the app's Keychain checkpoint and guest reservation
file, and encrypted loopback with Bonjour advertising disabled. The first
process exits after one acknowledged move, without leaving or calling the
host's background save. A second process must find the same room and host
key, reclaim the seat, recover the guest's view and turn, finish the match,
rematch and clear the checkpoint. The test never transfers a guest token in
the expected result file.

Use [the physical test sheet](PhysicalAcceptance.md) for real discovery,
two devices, lock and unlock, forced termination, and the permission prompts.
These process checks do not exercise the app's buttons or purchase gates.

## Run

Use a clean revision, XcodeGen and a scratch directory on a volume with
room for two independent builds. Set `SIM` to the UUID of a compatible,
reserved, already booted QA iPhone. Check existing jobs and locks first.
Run only one destination and one method at a time. The dedicated
`.PTProcess61` identifiers must be free of other test work. Keep unrelated
installations, simulators and saved games intact.

From the repository root, run in Bash with the selected Xcode toolchain.
Set `TMPDIR` to a writable scratch directory if needed.

```bash
set -euo pipefail
: "${SIM:?Reserve the QA iPhone and set SIM to its UUID}"
work=$(mktemp -d "${TMPDIR:-/tmp}/host-relaunch.XXXXXXXX")
echo "$work"
mkdir "$work/FuzhouMahjong"
git rev-parse HEAD
git archive HEAD | tar -x -C "$work/FuzhouMahjong"
cd "$work/FuzhouMahjong"

for app in BoardGames CardGames; do
  cp QA/HostRelaunchTests.swift "Apps/$app/Tests/"
  xcodegen generate --spec "Apps/$app/project.yml"
  args=(-workspace PlayTogether.xcworkspace -scheme "$app" -testPlan "$app"
        -derivedDataPath "$work/$app-dd" -parallel-testing-enabled NO
        -maximum-concurrent-test-simulator-destinations 1
        VALIDATION_BUNDLE_SUFFIX=.PTProcess61 CODE_SIGN_IDENTITY=-)
  tests="${app}Tests/HostRelaunchTests"
  xcodebuild "${args[@]}" -destination 'generic/platform=iOS Simulator' \
    -only-testing:"$tests" build-for-testing
  for step in Prepare Resume; do
    log="$work/$app-$step.log"
    xcodebuild "${args[@]}" -destination "platform=iOS Simulator,id=$SIM" \
      -resultBundlePath "$work/$app-$step.xcresult" \
      -only-testing:"$tests/test$step" test-without-building | tee "$log"
    grep -F 'Executed 1 test, with 0 failures' "$log"
    grep -E 'Saved after one acknowledged move in process|Restored process [0-9]+ in process' "$log"
  done
done
```

Check both process IDs and the result of each method. A build or a run
with zero tests is insufficient. Record the source revision, OS and
device model privately. The fixture contains generated game data. Keep
logs and result bundles local.

A successful prepare intentionally leaves a QA checkpoint. If the run
stops in between, keep the same installed QA app and run only Resume
against its original build. A mismatch stops the test before the room is
played or discarded. Preserve failed fixtures for diagnosis. Do not
reset the simulator or remove another run's reservation.
