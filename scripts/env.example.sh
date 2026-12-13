# Copy outside the repository and edit these paths for your Windows SDK.
MSVC="$HOME/sdk/VC/Tools/MSVC/REPLACE_VERSION"
SDKI="$HOME/sdk/WindowsKits/10/Include/REPLACE_VERSION"
SDKL="$HOME/sdk/WindowsKits/10/Lib/REPLACE_VERSION"
export CARGO_TARGET_DIR="$HOME/.cache/fishing-club/target"
export CC_x86_64_pc_windows_msvc=clang-cl CXX_x86_64_pc_windows_msvc=clang-cl AR_x86_64_pc_windows_msvc=llvm-lib
export CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_LINKER=lld-link
INC="/imsvc$MSVC/include /imsvc$SDKI/ucrt /imsvc$SDKI/um /imsvc$SDKI/shared /imsvc$SDKI/winrt"
export CFLAGS_x86_64_pc_windows_msvc="--target=x86_64-pc-windows-msvc -Wno-unused-command-line-argument -fuse-ld=lld-link $INC"
export CXXFLAGS_x86_64_pc_windows_msvc="$CFLAGS_x86_64_pc_windows_msvc"
export CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUSTFLAGS="-Lnative=$MSVC/lib/x64 -Lnative=$SDKL/ucrt/x64 -Lnative=$SDKL/um/x64"
