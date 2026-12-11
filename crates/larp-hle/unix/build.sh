#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Source: VIctory-Linux@2bde0309ac12 crates/victory-hle/unix/build.sh
# build.sh <folder of larp.exe>: builds larp_pages.so there (Wine only; optional). Run without the Windows
# cross-compile environment (CARGO_ENCODED_RUSTFLAGS and the like are left out).
set -e
out=${1:?folder of larp.exe}
env -u CARGO_ENCODED_RUSTFLAGS -u RUSTFLAGS rustc --edition 2024 --crate-type cdylib --target x86_64-unknown-linux-gnu \
    -O -C panic=abort -C link-arg=-nostdlib -C link-arg=-nostartfiles \
    -o "$out/larp_pages.so" "$(dirname "$0")/larp_pages.rs"
