//! The retail build's 16-bit-indexed range allocator (its node array at
//! `+0x908F020`): its free check. The slot-resize race is fixed by the
//! range-allocator hook 4.5.1 already has (`crate::hooks::range_allocator`,
//! `larp_game::hooks::RangeAllocator`); this adds the second fix.
//!
//! `+0xAD52D0` (is a node free) returns false for the two sentinels, but
//! `0xFFFF` is neither and passes. The `je` at `+0xAD52E2` becomes `jbe`,
//! so every index from the first sentinel on is not free.
//!
//! From lobomfz/VIctory-xmem PR #466 (vMohammad24), which fixes its issues
//! #436 and #142; there a player reported hours of play without the crash
//! that came after 30 to 60 minutes. Same build, same offsets; the bytes
//! were checked against the image here. `LARP_RANGE_ALLOCATOR_FIX=0`
//! leaves the check as it is.

/// The retail build's hash, as in `crate::hooks`.
const RETAIL_BUILD: &str = "b99f876b74d4a77f03af5f878223b27bd647b5c35a79d5decd9f716504239e93";

/// `je` over `cmp [first sentinel], cx` in the is-free check, and the `jbe`
/// put in its place (same target).
const IS_FREE_JUMP: usize = 0x0AD_52E2;
const STOCK_JUMP: [u8; 2] = [0x74, 0x0A];
const FIXED_JUMP: [u8; 2] = [0x76, 0x0A];

/// Places the free-check fix in the image at `base` if it is the retail
/// build. Call before the title runs.
pub fn install(blake3_hex: &str, base: usize) {
    if blake3_hex != RETAIL_BUILD {
        return;
    }
    if std::env::var_os("LARP_RANGE_ALLOCATOR_FIX").is_some_and(|v| v == "0") {
        tracing::info!("hook: range allocator free check left as it is (LARP_RANGE_ALLOCATOR_FIX=0)");
        return;
    }
    // SAFETY: the retail build (its hash), mapped at `base`, and no title
    // code runs yet; the patch compares the stock bytes before it writes,
    // and leaves the code as it was on an error.
    match unsafe { larp_loader::patch(base + IS_FREE_JUMP, &STOCK_JUMP, &FIXED_JUMP) } {
        Ok(()) => tracing::info!("hook: range allocator takes no index past its sentinels as free"),
        Err(e) => tracing::warn!("hook: range allocator free check not patched: {e}"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn free_check_only_turns_je_into_jbe() {
        assert_eq!(STOCK_JUMP[1], FIXED_JUMP[1]);
        assert_eq!((STOCK_JUMP[0], FIXED_JUMP[0]), (0x74, 0x76));
    }
}
