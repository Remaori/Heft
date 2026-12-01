#!/usr/bin/env bash
# Rebuilds, validates and installs Heft (VST3 and Audio Unit) on macOS with a single command.
# The macOS counterpart of build.ps1, with the same steps and options.
#
#   ./build.sh                    # build + pluginval (level 10) and auval + install
#   ./build.sh --strictness 5     # faster validation
#   ./build.sh --measure          # also measure the sound (HeftMeasure) and run the unit tests (HeftTests)
#   ./build.sh --skip-validation  # build and install only
#   ./build.sh --clean            # delete build/ and build from scratch
#   ./build.sh --host             # only build JUCE's AudioPluginHost, a second host for testing
#   ./build.sh --install-dir DIR  # install the VST3 somewhere else (default: ~/Library/Audio/Plug-Ins/VST3)
#
# The Audio Unit always goes to ~/Library/Audio/Plug-Ins/Components: macOS only finds it
# there, so it's validated after installing it, and uninstalled if anything fails.

set -euo pipefail

strictness=10
skipValidation=0
measure=0
clean=0
buildHost=0
installDir="$HOME/Library/Audio/Plug-Ins/VST3"
auDest="$HOME/Library/Audio/Plug-Ins/Components/Heft.component"
auInstalled=0   # 1 while an Audio Unit that hasn't passed every check is installed

step() { printf '\n\033[36m==> %s\033[0m\n' "$1"; }
fail()
{
    printf '\n\033[31mERROR: %s\033[0m\n' "$1"

    if [ "$auInstalled" = 1 ]; then
        rm -rf "$auDest"
        echo 'The Audio Unit was uninstalled.'
    fi

    exit 1
}

while [ $# -gt 0 ]; do
    case "$1" in
        --strictness)      strictness="${2:-}"; shift ;;
        --skip-validation) skipValidation=1 ;;
        --measure)         measure=1 ;;
        --clean)           clean=1 ;;
        --host)            buildHost=1 ;;
        --install-dir)     installDir="${2:-}"; shift ;;
        -h|--help)         sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *)                 fail "Unknown option: $1 (see ./build.sh --help)" ;;
    esac
    shift
done

case "$strictness" in
    [1-9]|10) ;;
    *) fail "--strictness must be a number from 1 to 10." ;;
esac
[ -n "$installDir" ] || fail "--install-dir needs a folder."

root="$(cd "$(dirname "$0")" && pwd)"
buildDir="$root/build"
pluginBuilt="$buildDir/Heft_artefacts/Release/VST3/Heft.vst3"
auBuilt="$buildDir/Heft_artefacts/Release/AU/Heft.component"
measureExe="$buildDir/HeftMeasure_artefacts/Release/HeftMeasure"
testsExe="$buildDir/HeftTests_artefacts/Release/HeftTests"
minMacOS=12.0   # CMAKE_OSX_DEPLOYMENT_TARGET in CMakeLists.txt
pluginvalDir="$root/tools/pluginval"
pluginvalExe="$pluginvalDir/pluginval.app/Contents/MacOS/pluginval"
pluginvalUrl="https://github.com/Tracktion/pluginval/releases/download/v1.0.4/pluginval_macOS.zip"

# The architectures to test: on Apple Silicon, the Intel code too (it needs Rosetta).
archs="$(uname -m)"
if [ "$archs" = arm64 ]; then archs='arm64 x86_64'; fi

command -v cmake > /dev/null || fail 'CMake not found. Install it with "brew install cmake".'
xcode-select -p > /dev/null 2>&1 || fail 'Xcode not found. Install Xcode from the App Store and open it once.'

getPluginval() {
    [ -x "$pluginvalExe" ] && return
    step 'Downloading pluginval v1.0.4'
    mkdir -p "$pluginvalDir"
    # GitHub's download servers sometimes turn a request down once (e.g. "618 jwt:expired"):
    # up to 3 tries, each asking GitHub for a fresh link. --retry-all-errors because
    # --retry alone skips codes like 618 (it needs curl 7.71; macOS 12 has 7.79).
    curl -fsSL --retry 2 --retry-all-errors --retry-delay 10 -o "$pluginvalDir/pluginval_macOS.zip" "$pluginvalUrl" \
        || fail "Couldn't download pluginval from $pluginvalUrl"
    unzip -oq "$pluginvalDir/pluginval_macOS.zip" -d "$pluginvalDir"
    [ -x "$pluginvalExe" ] || fail "pluginval not found at $pluginvalExe after unzipping."
}

# Xcode prints every command it runs; -quiet keeps only warnings and errors.
build() { cmake --build "$1" --config Release --target "$2" -- -quiet; }

# What people install: both architectures, the minimum macOS and a valid signature.
checkBundle() {
    local binary="$1/Contents/MacOS/Heft" arch
    for arch in arm64 x86_64; do
        lipo "$binary" -verify_arch "$arch" || fail "$1 has no $arch code."
        [ "$(vtool -arch "$arch" -show-build "$binary" | awk '$1 == "minos" { print $2 }')" = "$minMacOS" ] \
            || fail "The $arch code in $1 isn't built for macOS $minMacOS."
    done
    codesign --verify --deep --strict "$1" || fail "$1 doesn't have a valid signature."
}

# --- Optional: JUCE's AudioPluginHost, to test Heft in a second host -------------
# Uses the JUCE source the normal build already downloaded (no second download) and
# its own folder, build/juce-host. Later runs only rebuild what changed.
if [ "$buildHost" = 1 ]; then
    juceSource="$buildDir/_deps/juce-src"
    hostDir="$buildDir/juce-host"
    hostApp="$hostDir/extras/AudioPluginHost/AudioPluginHost_artefacts/Release/AudioPluginHost.app"

    if [ ! -f "$juceSource/CMakeLists.txt" ]; then
        step 'Configuring the project first (downloads JUCE, takes a few minutes)'
        cmake -S "$root" -B "$buildDir" -G Xcode || fail 'CMake configuration failed.'
    fi

    if [ ! -f "$hostDir/CMakeCache.txt" ]; then
        step 'Configuring the JUCE extras'
        cmake -S "$juceSource" -B "$hostDir" -G Xcode -DJUCE_BUILD_EXTRAS=ON -DJUCE_BUILD_EXAMPLES=OFF \
            || fail 'Configuring the AudioPluginHost failed.'
    fi

    step 'Building the AudioPluginHost (the first time takes a few minutes)'
    build "$hostDir" AudioPluginHost || fail 'Building the AudioPluginHost failed.'
    [ -d "$hostApp" ] || fail "AudioPluginHost.app not found at $hostApp"

    printf '\n\033[32mAudioPluginHost ready in %s s:\033[0m\n  %s\n' "$SECONDS" "$hostApp"
    echo 'To load Heft in it, see "Testing in a second host" in the README.'
    exit 0
fi

# --- 1. Configure --------------------------------------------------------------
if [ "$clean" = 1 ] && [ -d "$buildDir" ]; then
    step 'Deleting build/'
    rm -rf "$buildDir"
fi

# Every time: after a change in CMakeLists.txt, Xcode would build once more with the old
# settings if the project were only regenerated during the build.
step 'Configuring the project (the first time it downloads JUCE, takes a few minutes)'
cmake -S "$root" -B "$buildDir" -G Xcode || fail 'CMake configuration failed.'

# --- 2. Build ------------------------------------------------------------------
step 'Building in Release'
build "$buildDir" Heft_VST3 || fail 'Build failed. Check the errors above.'
build "$buildDir" Heft_AU || fail 'Building the Audio Unit failed. Check the errors above.'
[ -d "$pluginBuilt" ] || fail "Built plugin not found at $pluginBuilt"
[ -d "$auBuilt" ] || fail "Built Audio Unit not found at $auBuilt"
checkBundle "$pluginBuilt"
checkBundle "$auBuilt"

# --- 3. Install the Audio Unit, so that macOS (and auval) can find it ----------
step "Installing the Audio Unit to ${auDest%/*}"
mkdir -p "${auDest%/*}"
rm -rf "$auDest"
cp -R "$auBuilt" "$auDest"
auInstalled=1
checkBundle "$auDest"
# macOS keeps a list of the Audio Units it found; restarting this service makes it look again.
killall -9 AudioComponentRegistrar 2> /dev/null || true

# --- 4. Validate ---------------------------------------------------------------
if [ "$skipValidation" = 0 ]; then
    getPluginval
    step "Validating with pluginval (strictness $strictness)"
    logDir="$buildDir/pluginval"
    "$pluginvalExe" --strictness-level "$strictness" --output-dir "$logDir" --validate "$pluginBuilt" \
        || fail "pluginval found errors (log in $logDir). The plugin was NOT installed."
    "$pluginvalExe" --strictness-level "$strictness" --output-dir "$logDir" --validate "$auDest" \
        || fail "pluginval found errors in the Audio Unit (log in $logDir). The plugin was NOT installed."
    printf '\033[32mpluginval: all tests passed.\033[0m\n'

    for arch in $archs; do
        step "Validating the Audio Unit with auval ($arch)"
        auvalLog="$buildDir/auval-$arch.log"
        { arch "-$arch" auval -v aufx Hft1 Rnau > "$auvalLog" 2>&1 && grep -q 'AU VALIDATION SUCCEEDED' "$auvalLog"; } \
            || fail "auval found errors ($arch, log in $auvalLog). The plugin was NOT installed."
        printf '\033[32mauval: AU VALIDATION SUCCEEDED.\033[0m\n'
    done
fi

if [ "$measure" = 1 ]; then
    build "$buildDir" HeftMeasure || fail 'Building HeftMeasure failed.'
    build "$buildDir" HeftTests || fail 'Building HeftTests failed.'

    for arch in $archs; do
        step "Measuring the sound (HeftMeasure, $arch)"
        arch "-$arch" "$measureExe" "$pluginBuilt" || fail "Some measurements failed ($arch). The plugin was NOT installed."

        step "Measuring the Audio Unit (HeftMeasure, $arch)"
        arch "-$arch" "$measureExe" "$auDest" || fail "Some measurements of the Audio Unit failed ($arch). The plugin was NOT installed."

        step "Checking that the Audio Unit sounds like the VST3 ($arch)"
        nullDir="$buildDir/null/vst3-$arch"
        rm -rf "$nullDir"
        arch "-$arch" "$measureExe" "$pluginBuilt" --null-render "$nullDir" > /dev/null \
            || fail "Rendering the VST3 for the comparison failed ($arch)."
        arch "-$arch" "$measureExe" "$auDest" --null-compare "$nullDir" \
            || fail "The Audio Unit doesn't sound like the VST3 ($arch). The plugin was NOT installed."

        step "Running the unit tests (HeftTests, $arch)"
        arch "-$arch" "$testsExe" || fail "Some unit tests failed ($arch). The plugin was NOT installed."
    done
fi

# --- 5. Install the VST3 -------------------------------------------------------
step "Installing to $installDir"
mkdir -p "$installDir"
dest="$installDir/Heft.vst3"
# Delete and copy rather than overwrite: a host that has the old one loaded keeps
# running it safely until it restarts.
rm -rf "$dest"
cp -R "$pluginBuilt" "$dest"
checkBundle "$dest"
auInstalled=0   # everything passed: the Audio Unit stays

printf '\n\033[32mDone in %s s. Plugins installed at:\033[0m\n  %s\n  %s\n' "$SECONDS" "$dest" "$auDest"
echo 'If REAPER is open, quit and reopen it to load this build. If Heft is new to it:'
echo 'Settings (Cmd+,) > Plug-ins > VST > Re-scan. Logic and GarageBand: quit and reopen them.'
