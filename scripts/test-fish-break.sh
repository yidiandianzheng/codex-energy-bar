#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
testdir=$(mktemp -d "${TMPDIR:-/tmp}/fish-break.XXXXXXXX")
trap 'rm -r -- "$testdir"' EXIT
swiftc -swift-version 5 -sdk "${CODEX_PET_ENERGY_SDK:-$(xcrun --show-sdk-path)}" \
    Sources/CodexPetEnergy/{WorkSession,WorkSessionController,BreakSlogan,BreakKnowledge,BreakLibraryView,BreakReminderPanel,EnergyPanelSurfaceModifier,EnergyPanelMaterial,EnergyVisualStyle,EnergyTypography,BreakDance,RestBird,FishBreakArt,FishBreakPanel,RingAudio}.swift \
    Tests/FishBreakPresentationTests.swift -o "$testdir/probe"
"$testdir/probe"
