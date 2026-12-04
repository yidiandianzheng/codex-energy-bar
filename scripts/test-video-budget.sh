#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/compute-ring-video-budget.XXXXXX")
trap 'rm -rf "$TEST_DIR"' EXIT
SDK="${CODEX_PET_ENERGY_SDK:-$(xcrun --show-sdk-path)}"
SOURCES=(
    Sources/CodexPetEnergy/CreditAlert.swift
    Sources/CodexPetEnergy/VideoComputeModels.swift
    Sources/CodexPetEnergy/XiaoyunqueVideoComputeParsing.swift
    Sources/CodexPetEnergy/VideoHeatOrder.swift
    Sources/CodexPetEnergy/VideoHeatSource.swift
    Sources/CodexPetEnergy/VideoBudgetEngine.swift
    Sources/CodexPetEnergy/LibTVAnnualPlan.swift
    Sources/CodexPetEnergy/VideoCostComparison.swift
    Sources/CodexPetEnergy/VideoCreditConversion.swift
    Sources/CodexPetEnergy/VideoPlatformReferencePrice.swift
    Sources/CodexPetEnergy/VideoPriceImport.swift
)
for suite in VideoCostComparisonTests VideoHeatOrderTests VideoHeatSourceTests VideoBudgetEngineTests VideoBudgetConversionTests VideoPriceImportTests VideoBudgetWorkflowTests; do
    swiftc -swift-version 5 -sdk "$SDK" -module-cache-path "$TEST_DIR/modules" -parse-as-library \
        "${SOURCES[@]}" "Tests/$suite.swift" -o "$TEST_DIR/$suite"
    "$TEST_DIR/$suite"
done
