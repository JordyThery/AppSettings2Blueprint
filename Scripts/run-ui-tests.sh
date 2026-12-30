#!/bin/zsh
# Runs the UI tests (AppSettings2BlueprintUITests) against the Debug build.
# They need no Jamf connection: they drive the rule builder, the lookups and
# local files only. Pass the tests to run, a class or a single test:
#   Scripts/run-ui-tests.sh RuleBuilderUITests/testIOSAppList
# Without a test name it stops. The full suite takes long and runs only with:
#   Scripts/run-ui-tests.sh --all
# The first run asks macOS to allow UI automation for Xcode's test runner.
set -e
usage() {
    print -u2 -r -- "$1"
    print -u2 -r -- "Run one or more tests:  Scripts/run-ui-tests.sh RuleBuilderUITests/testIOSAppList"
    print -u2 -r -- "Run the full suite:     Scripts/run-ui-tests.sh --all"
    exit 2
}
# Checked before the lock and the build, so a mistake stops at once.
(( $# > 0 )) || usage "No test name given: nothing was run."
if [[ "$*" != "--all" ]]; then
    for test in "$@"; do
        case $test in
            "") usage "An empty test name was given: nothing was run." ;;
            --all) usage "--all runs the full suite and can't be combined with test names: nothing was run." ;;
            -*) usage "Unknown option $test: nothing was run." ;;
        esac
        [[ $test =~ '^[A-Za-z0-9_]+(/[A-Za-z0-9_]+)?$' ]] || usage "\"$test\" isn't a test name (Class or Class/testName): nothing was run."
    done
fi
# One UI test or release check of a Mac app at a time on this Mac, across all apps and sessions
# (JTKit's shared lock): waits its turn. Without JTKit on this Mac it runs as is.
TEST_LOCK="$HOME/Developer/JTKit/Scripts/test-lock.sh"
if [ -x "$TEST_LOCK" ]; then
    "$TEST_LOCK" --held && held=0 || held=$?
    case $held in 0) ;; 1) exec "$TEST_LOCK" "AppSettings2Blueprint UI tests" "$0" "$@" ;; *) exit "$held" ;; esac
fi

cd "$(dirname "$0")/.."
WORK="$(mktemp -d /tmp/as2b-uitests.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

xcodebuild build-for-testing -project AppSettings2Blueprint.xcodeproj -scheme AppSettings2BlueprintUITests \
    -destination "platform=macOS,arch=arm64" -derivedDataPath "$WORK/DerivedData" -quiet

ONLY=()   # empty with --all: the full suite
[[ "$*" == "--all" ]] || for test in "$@"; do ONLY+=("-only-testing:AppSettings2BlueprintUITests/$test"); done

set +e
xcodebuild test-without-building -project AppSettings2Blueprint.xcodeproj -scheme AppSettings2BlueprintUITests \
    -destination "platform=macOS,arch=arm64" -derivedDataPath "$WORK/DerivedData" "${ONLY[@]}" > "$WORK/test.log" 2>&1
STATUS=$?
set -e
grep -E "error:|Test Case .*(passed|failed)|Executed [0-9]+ test" "$WORK/test.log" || tail -40 "$WORK/test.log"
if (( STATUS != 0 )); then
    # The failing test's accessibility tree, printed by the test case's tearDown.
    sed -n '/UIDUMP-BEGIN/,/UIDUMP-END/p' "$WORK/test.log" | head -400 > "$WORK/uidump.txt"
    if [[ -s "$WORK/uidump.txt" ]]; then cp "$WORK/uidump.txt" /tmp/as2b-uidump.txt; echo "UI tree of the failure: /tmp/as2b-uidump.txt"; fi
fi
# Screenshots (failures, and the ones tests keep on purpose) are attachments in the result bundle.
RESULT="$(ls -td "$WORK"/DerivedData/Logs/Test/*.xcresult 2>/dev/null | head -1)"
rm -rf /tmp/as2b-uitest-attachments
if [[ -n "$RESULT" ]] && xcrun xcresulttool export attachments --path "$RESULT" --output-path /tmp/as2b-uitest-attachments >/dev/null 2>&1 \
    && [[ -n "$(ls -A /tmp/as2b-uitest-attachments 2>/dev/null)" ]]; then
    echo "Screenshots: /tmp/as2b-uitest-attachments"
fi
exit $STATUS
