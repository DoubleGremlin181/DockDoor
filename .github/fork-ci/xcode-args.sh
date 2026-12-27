# Sourced by the CI steps: the xcodebuild arguments shared by build and test.
XCODE_ARGS=(
    -project DockDoor.xcodeproj -scheme DockDoor -destination platform=macOS
    -derivedDataPath build/ci.noindex -skipMacroValidation -skipPackagePluginValidation
    CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
)
if [[ -n ${LINKER_OVERRIDE:-} ]]; then
    XCODE_ARGS+=("$LINKER_OVERRIDE")
fi
