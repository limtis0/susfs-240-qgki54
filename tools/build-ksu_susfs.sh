#!/usr/bin/env bash
#
# Build the SUSFS 2.4.0 userspace CLI (ksu_susfs) as a static aarch64 binary.
#
# The upstream CLI is an Android NDK project (ksu_susfs/jni/Android.mk). This
# script keeps the same C sources and builds them with the glibc cross compiler
# in the moonstone-kbuild container instead.
#
# Container:  moonstone-kbuild:1 (Ubuntu 22.04, aarch64; gcc 11.4.0)
# Volume:     b1-cli (scratch copy of the sources, reused between runs)
# Compiler:   /usr/bin/aarch64-linux-gnu-gcc, i.e. gcc-aarch64-linux-gnu.
#             It is preinstalled in the image. Because the image itself is
#             arm64 the binary is a native gcc symlink; on an amd64 host the
#             same package name is installed from apt if it is missing.
#
# Compatibility edits (all recorded in tools/patches/):
#   1. features/sus_kstat.c: st_{a,m,c}time_nsec and st_{a,m,c}timensec are
#      bionic-only struct stat members. glibc spells them
#      st_{a,m,c}tim.tv_nsec. Six field accesses changed; values are identical.
#   2. includes/susfs_utils.h includes <android/log.h>, which glibc lacks.
#      tools/compat/android/log.h is a local stub: the CLI never calls the NDK
#      logging functions (its log() macro is printf), so the stub only
#      satisfies the include.
#   3. PATH_MAX is supplied as -DPATH_MAX=4096, the same value bionic uses and
#      the value used for the earlier 1.5.5 CLI port. The sources use PATH_MAX
#      without including <limits.h>.
#
# Usage:  ./tools/build-ksu_susfs.sh
# Env:    SUSFS_SRC   checkout directory (default /tmp/susfs4ksu-240)
#         IMAGE       container image     (default moonstone-kbuild:1)
#         VOLUME      docker volume       (default b1-cli)
#
set -euo pipefail

SUSFS_REPO_URL="https://gitlab.com/simonpunk/susfs4ksu.git"
SUSFS_BRANCH="gki-android13-5.10"
SUSFS_COMMIT="bd01caf9ca7c20a2aa87499850c3cc109d9ab88c"

IMAGE="${IMAGE:-moonstone-kbuild:1}"
VOLUME="${VOLUME:-b1-cli}"
SUSFS_SRC="${SUSFS_SRC:-/tmp/susfs4ksu-240}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_BIN="$SCRIPT_DIR/ksu_susfs"

die() { echo "error: $*" >&2; exit 1; }

command -v docker >/dev/null 2>&1 || die "docker is not installed"
docker image inspect "$IMAGE" >/dev/null 2>&1 || \
	die "image $IMAGE not found; build or load moonstone-kbuild:1 first"

# --- 1. Upstream sources at the exact 2.4.0 commit -------------------------
if [ ! -d "$SUSFS_SRC/.git" ]; then
	echo "[*] cloning $SUSFS_REPO_URL ($SUSFS_BRANCH)"
	rm -rf "$SUSFS_SRC"
	git clone --depth 1 --branch "$SUSFS_BRANCH" \
		"$SUSFS_REPO_URL" "$SUSFS_SRC"
fi

if [ "$(git -C "$SUSFS_SRC" rev-parse HEAD)" != "$SUSFS_COMMIT" ]; then
	echo "[*] checking out $SUSFS_COMMIT"
	git -C "$SUSFS_SRC" fetch --depth 1 origin "$SUSFS_COMMIT" || true
	git -C "$SUSFS_SRC" -c advice.detachedHead=false checkout "$SUSFS_COMMIT"
fi

[ "$(git -C "$SUSFS_SRC" rev-parse HEAD)" = "$SUSFS_COMMIT" ] || \
	die "$SUSFS_SRC is not at $SUSFS_COMMIT"
[ -f "$SUSFS_SRC/ksu_susfs/jni/main.c" ] || \
	die "CLI sources not found under $SUSFS_SRC/ksu_susfs/jni"

# --- 2. Build in the container ---------------------------------------------
docker volume create "$VOLUME" >/dev/null

echo "[*] building in $IMAGE (volume $VOLUME)"
docker run --rm \
	-v "$SUSFS_SRC/ksu_susfs:/src:ro" \
	-v "$SCRIPT_DIR/compat:/compat:ro" \
	-v "$SCRIPT_DIR/patches:/patches:ro" \
	-v "$SCRIPT_DIR:/out" \
	-v "$VOLUME:/work" \
	"$IMAGE" bash -euc '
		if ! command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
			apt-get update
			DEBIAN_FRONTEND=noninteractive apt-get install -y \
				--no-install-recommends gcc-aarch64-linux-gnu
		fi

		rm -rf /work/src
		cp -a /src /work/src
		cd /work/src/jni

		# Glibc compatibility edits; see the header of this script.
		patch -p1 --batch --forward \
			< /patches/ksu_susfs-2.4.0-glibc.patch

		aarch64-linux-gnu-gcc \
			-static -O2 -s \
			-DPATH_MAX=4096 \
			-fstack-protector-strong -D_FORTIFY_SOURCE=2 \
			-ffunction-sections -fdata-sections -Wl,--gc-sections \
			-I /compat -I includes \
			-o /out/ksu_susfs \
			main.c susfs_utils.c features/*.c

		chmod 0755 /out/ksu_susfs

		readelf -h /out/ksu_susfs | grep -q "Machine:.*AArch64"
		if readelf -d /out/ksu_susfs 2>/dev/null | grep -q NEEDED; then
			echo "error: binary is dynamically linked" >&2
			exit 1
		fi

		rm -rf /work/src
	'

# --- 3. Verify on the host --------------------------------------------------
[ -f "$OUT_BIN" ] || die "build produced no binary"

SIZE="$(stat -f%z "$OUT_BIN" 2>/dev/null || stat -c%s "$OUT_BIN")"
SHA="$(shasum -a 256 "$OUT_BIN" 2>/dev/null | awk '{print $1}' || \
	sha256sum "$OUT_BIN" | awk '{print $1}')"

if command -v file >/dev/null 2>&1; then
	FILE_OUT="$(file "$OUT_BIN")"
	case "$FILE_OUT" in
		*ELF*64-bit*LSB*aarch64*statically*linked*) ;;
		*) die "unexpected file type: $FILE_OUT" ;;
	esac
	echo "[*] $FILE_OUT"
fi

echo "[+] $OUT_BIN"
echo "    size:   $SIZE bytes"
echo "    sha256: $SHA"
