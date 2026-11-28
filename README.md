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
5. The workflow packages the verified patched recovery as `fastbootd-recovery.tar.md5` for Odin.

A successful GitHub upload alone is not proof that a recovery is compatible or boots Fastbootd. This workflow builds a recovery image; it does not install a ROM or flash the phone.

## Credits

- [Phhusson](https://github.com/phhusson) — original Samsung Fastbootd recovery patching work.
- [James Nguyen](https://github.com/thongass000) — earlier script simplification and improvements.
