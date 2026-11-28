#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK="$ROOT/unpack"
RECOVERY_BIN="$WORK/system/bin/recovery"

# This patch is for the exact SM-A022G / A022GDXS3BWH1 recovery binary.
# GetFastbootdPermission() is a 32-bit ARM function. Its final return copies
# r5 into r0. Force the boolean result to 1 (true) by changing mov r0,r5
# to movs r0,#1. The 16-byte context below is unique in this binary.
EXPECTED_STOCK_RECOVERY_SHA256="004d0a122ed1f5579b1398e048cf386d14347608ca37a45266ccd6d9b4b08658"
EXPECTED_PATCHED_RECOVERY_SHA256="b22362057ce529953defce22ffb35fc0ce9d8af6a6a050ab33c14ad6c43dc3e0"
PATCH_OFFSET="0x34098"
PATCH_FROM="069824f032ec30680799401a03d12846"
PATCH_TO="069824f032ec30680799401a03d10120"

command -v python3 >/dev/null 2>&1 || {
  echo "ERROR: python3 is required." >&2
  exit 1
}
test -x "$ROOT/magiskboot" || {
  echo "ERROR: magiskboot is missing or not executable: $ROOT/magiskboot" >&2
  exit 1
}
test -s "$ROOT/r.img" || {
  echo "ERROR: r.img is missing. Run script1.sh first." >&2
  exit 1
}

rm -rf "$WORK" "$ROOT/verify"
mkdir -p "$WORK"
cd "$WORK"

"$ROOT/magiskboot" unpack "$ROOT/r.img"
"$ROOT/magiskboot" cpio ramdisk.cpio extract

test -s "$RECOVERY_BIN" || {
  echo "ERROR: system/bin/recovery was not extracted." >&2
  exit 1
}
test -s "$WORK/system/bin/fastbootd" || {
  echo "ERROR: system/bin/fastbootd is missing; this recovery cannot provide Fastbootd." >&2
  exit 1
}

echo "Checking exact stock recovery executable..."
python3 - "$RECOVERY_BIN" "$EXPECTED_STOCK_RECOVERY_SHA256" "$PATCH_FROM" "$PATCH_OFFSET" <<'PY'
import hashlib, pathlib, sys
path = pathlib.Path(sys.argv[1])
expected_hash, patch_hex, expected_offset = sys.argv[2:]
data = path.read_bytes()
actual_hash = hashlib.sha256(data).hexdigest()
if actual_hash != expected_hash:
    raise SystemExit(
        "ERROR: unsupported recovery binary.\n"
        f"Expected SHA256: {expected_hash}\n"
        f"Actual SHA256:   {actual_hash}\n"
        "No image will be produced. This patch is specifically for "
        "SM-A022G firmware A022GDXS3BWH1."
    )
pattern = bytes.fromhex(patch_hex)
positions = [i for i in range(len(data)) if data.startswith(pattern, i)]
actual_offset = f"0x{positions[0]:x}" if positions else "not found"
if len(positions) != 1 or actual_offset.lower() != expected_offset.lower():
    raise SystemExit(
        "ERROR: Fastbootd patch pattern is not unique at the expected offset.\n"
        f"Found {len(positions)} match(es); first offset: {actual_offset}.\n"
        "No image will be produced."
    )
print(f"Stock executable SHA256 verified: {actual_hash}")
print(f"Unique patch target verified at {actual_offset}")
PY

echo "Applying the A022G Fastbootd permission patch..."
"$ROOT/magiskboot" hexpatch "$RECOVERY_BIN" "$PATCH_FROM" "$PATCH_TO" | tee "$ROOT/fastbootd-hexpatch.log"

python3 - "$RECOVERY_BIN" "$PATCH_FROM" "$PATCH_TO" "$EXPECTED_PATCHED_RECOVERY_SHA256" "$PATCH_OFFSET" <<'PY'
import hashlib, pathlib, sys
path = pathlib.Path(sys.argv[1])
before, after, expected_hash, expected_offset = sys.argv[2:]
data = path.read_bytes()
old = bytes.fromhex(before)
new = bytes.fromhex(after)
actual_hash = hashlib.sha256(data).hexdigest()
positions = [i for i in range(len(data)) if data.startswith(new, i)]
if old in data or len(positions) != 1 or f"0x{positions[0]:x}".lower() != expected_offset.lower():
    raise SystemExit("ERROR: Post-patch verification failed.")
if actual_hash != expected_hash:
    raise SystemExit(
        "ERROR: Patched executable hash mismatch.\n"
        f"Expected: {expected_hash}\nActual:   {actual_hash}"
    )
print(f"Patched executable SHA256 verified: {actual_hash}")
print(f"Patched return instruction verified at {expected_offset}")
PY

cd "$WORK"
"$ROOT/magiskboot" cpio ramdisk.cpio 'add 0755 system/bin/recovery system/bin/recovery'
"$ROOT/magiskboot" repack "$ROOT/r.img" "$WORK/new-boot.img"
test -s "$WORK/new-boot.img" || {
  echo "ERROR: magiskboot did not create new-boot.img." >&2
  exit 1
}
cp "$WORK/new-boot.img" "$ROOT/recovery-patched.img"

# Re-open the newly packed image and verify that the change survived repacking.
mkdir -p "$ROOT/verify"
cd "$ROOT/verify"
"$ROOT/magiskboot" unpack "$ROOT/recovery-patched.img"
"$ROOT/magiskboot" cpio ramdisk.cpio extract

python3 - "$ROOT/verify/system/bin/recovery" "$EXPECTED_PATCHED_RECOVERY_SHA256" "$PATCH_TO" "$PATCH_OFFSET" <<'PY'
import hashlib, pathlib, sys
path = pathlib.Path(sys.argv[1])
expected_hash, patch_hex, expected_offset = sys.argv[2:]
data = path.read_bytes()
actual_hash = hashlib.sha256(data).hexdigest()
pattern = bytes.fromhex(patch_hex)
positions = [i for i in range(len(data)) if data.startswith(pattern, i)]
if actual_hash != expected_hash or len(positions) != 1 or f"0x{positions[0]:x}".lower() != expected_offset.lower():
    raise SystemExit("ERROR: Repacked recovery failed verification. Do not flash it.")
print("FINAL IMAGE VERIFIED")
print(f"system/bin/recovery SHA256: {actual_hash}")
print(f"Fastbootd permission patch present at {expected_offset}")
PY

echo "SUCCESS: verified Fastbootd recovery image: $ROOT/recovery-patched.img"
