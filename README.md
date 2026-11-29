# SM-A022G Fastbootd Recovery Patcher

This fork is configured specifically for the Samsung Galaxy A02 **SM-A022G** running stock firmware **A022GDXS3BWH1** (Android 11, bootloader binary 3).

**Important:** `script2.sh` checks the SHA-256 of the extracted `system/bin/recovery` executable, confirms that the A022G Fastbootd permission patch occurs exactly once, and verifies the patched executable after repacking. Other models or firmware builds are intentionally rejected. Do not remove these checks just to make another build pass.

## Build instructions

1. Extract `recovery.img` from the AP package for **A022GDXS3BWH1**. Do not use a recovery from SM-A022M, SM-A022F, or another firmware build.
2. Upload that exact `recovery.img` to a file host that provides a direct download URL.
3. Open the **Actions** tab, select **RECOVERY**, choose **Run workflow**, and paste the direct URL into `RECOVERY_URL`.
4. Download the artifact only if the job completes successfully and its logs show:
   - `Stock executable SHA256 verified`
   - `Patched executable SHA256 verified`
   - `FINAL IMAGE VERIFIED`
5. The `RECOVERY-V2` workflow packages the experimental V2 recovery as `fastbootd-recovery-v2.tar.md5` for Odin.

V2 replaces the conditional BNE branch at the verified SM-A022G/BWH1 patch site with a Thumb NOP, then sets `r0=1`, keeping the existing function epilogue. This is an experimental second patch because V1 passed binary checks and Odin accepted it, but Fastbootd was not confirmed on-device. A successful GitHub build or Odin `PASS` is not proof that Fastbootd boots. Verify Fastbootd on the phone before installing any GSI.

## Credits

- [Phhusson](https://github.com/phhusson) — original Samsung Fastbootd recovery patching work.
- [James Nguyen](https://github.com/thongass000) — earlier script simplification and improvements.
