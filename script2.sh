#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK="$ROOT/unpack"
RECOVERY_BIN="$WORK/system/bin/recovery"

# Experimental V2 patch for the exact SM-A022G / A022GDXS3BWH1 recovery binary.
# V1 changed MOV r0,r5 to MOVS r0,#1 but left the preceding BNE branch intact.
# That branch could skip the forced result. V2 neutralizes that BNE with Thumb
# NOP (00bf), then sets r0=1 (0120), retaining the function's normal epilogue.
# This is an experimental test build, not proof of on-device Fastbootd support.
EXPECTED_STOCK_RECOVERY_SHA256="004d0a122ed1f5579b1398e048cf386d14347608ca37a45266ccd6d9b4b08658"
PATCH_OFFSET="0x34098"
PATCH_FROM="069824f032ec30680799401a03d12846"
PATCH_TO="069824f032ec30680799401a00bf0120"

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

python3 - "$RECOVERY_BIN" "$PATCH_FROM" "$PATCH_TO" "$PATCH_OFFSET" "$ROOT/patched-executable.sha256" <<'PY'
import hashlib, pathlib, sys
path = pathlib.Path(sys.argv[1])
before, after, expected_offset, hash_file = sys.argv[2:]
data = path.read_bytes()
old = bytes.fromhex(before)
new = bytes.fromhex(after)
actual_hash = hashlib.sha256(data).hexdigest()
positions = [i for i in range(len(data)) if data.startswith(new, i)]
if old in data or len(positions) != 1 or f"0x{positions[0]:x}".lower() != expected_offset.lower():
    raise SystemExit("ERROR: V2 post-patch bytes/offset verification failed.")
pathlib.Path(hash_file).write_text(actual_hash + "\n", encoding="ascii")
print(f"V2 patched executable SHA256: {actual_hash}")
print(f"V2 NOP + MOVS instructions verified at {expected_offset}")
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

python3 - "$ROOT/verify/system/bin/recovery" "$PATCH_TO" "$PATCH_OFFSET" "$ROOT/patched-executable.sha256" <<'PY'
import hashlib, pathlib, sys
path = pathlib.Path(sys.argv[1])
patch_hex, expected_offset, hash_file = sys.argv[2:]
data = path.read_bytes()
actual_hash = hashlib.sha256(data).hexdigest()
expected_hash = pathlib.Path(hash_file).read_text(encoding="ascii").strip()
pattern = bytes.fromhex(patch_hex)
positions = [i for i in range(len(data)) if data.startswith(pattern, i)]
if actual_hash != expected_hash or len(positions) != 1 or f"0x{positions[0]:x}".lower() != expected_offset.lower():
    raise SystemExit("ERROR: Repacked V2 recovery failed verification. Do not flash it.")
print("FINAL V2 IMAGE VERIFIED")
print(f"system/bin/recovery SHA256: {actual_hash}")
print(f"V2 Fastbootd patch present at {expected_offset}")
PY

echo "SUCCESS: verified Fastbootd recovery image: $ROOT/recovery-patched.img"
