#!/usr/bin/env bash
set -euo pipefail

SUSFS_REPO_URL="https://gitlab.com/simonpunk/susfs4ksu.git"
SUSFS_BRANCH="gki-android13-5.10"
SUSFS_COMMIT="bd01caf9ca7c20a2aa87499850c3cc109d9ab88c"

IMAGE="${IMAGE:-moonstone-kbuild:1}"
VOLUME="${VOLUME:-b1-cli}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SUSFS_SRC="${SUSFS_SRC:-$PROJECT_ROOT/work/susfs4ksu-240}"

OUT_BIN="$SCRIPT_DIR/ksu_susfs"
OUT_TMP="$SCRIPT_DIR/ksu_susfs.new"
SHA_FILE="$SCRIPT_DIR/ksu_susfs.sha256"
trap 'rm -f "$OUT_TMP"' EXIT

die() {
    echo "error: $*" >&2; exit 1
}

sha256_of() {
    local path="$1"

    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$path" | awk '{print $1}'
    else
        shasum -a 256 "$path" | awk '{print $1}'
    fi
}

remove_tree() {
    local path="$1"

    case "$path" in
        "" | / | "${HOME:-}" | "${HOME:-}/")
            die "refusing to remove unsafe path: '$path'"
            ;;
    esac

    rm -rf -- "$path"
}

require_docker_image() {
    command -v docker >/dev/null 2>&1 || die "docker is not installed"
    docker image inspect "$IMAGE" >/dev/null 2>&1 ||
        die "image $IMAGE not found; build it with: docker build -t $IMAGE $SCRIPT_DIR"
}

require_cross_compiler() {
    docker run --rm "$IMAGE" aarch64-linux-gnu-gcc --version >/dev/null 2>&1 ||
        die "aarch64-linux-gnu-gcc not found in $IMAGE; rebuild the image from $SCRIPT_DIR/Dockerfile"
}

clone_sources_if_missing() {
    if [ ! -d "$SUSFS_SRC/.git" ]; then
        echo "[*] cloning $SUSFS_REPO_URL ($SUSFS_BRANCH)"
        remove_tree "$SUSFS_SRC"
        git clone --depth 1 --branch "$SUSFS_BRANCH" \
            "$SUSFS_REPO_URL" "$SUSFS_SRC"
    fi
}

checkout_pinned_sources() {
    if [ "$(git -C "$SUSFS_SRC" rev-parse HEAD)" != "$SUSFS_COMMIT" ]; then
        echo "[*] checking out $SUSFS_COMMIT"
        git -C "$SUSFS_SRC" fetch --depth 1 origin "$SUSFS_COMMIT" || true
        git -C "$SUSFS_SRC" -c advice.detachedHead=false checkout "$SUSFS_COMMIT"
    fi
}

assert_sources_pinned() {
    [ "$(git -C "$SUSFS_SRC" rev-parse HEAD)" = "$SUSFS_COMMIT" ] ||
        die "$SUSFS_SRC is not at $SUSFS_COMMIT"
    [ -f "$SUSFS_SRC/ksu_susfs/jni/main.c" ] ||
        die "CLI sources not found under $SUSFS_SRC/ksu_susfs/jni"
}

build_in_container() {
    docker volume create "$VOLUME" >/dev/null

    echo "[*] building in $IMAGE (volume $VOLUME)"
    docker run --rm \
        -v "$SUSFS_SRC/ksu_susfs:/src:ro" \
        -v "$SCRIPT_DIR/compat:/compat:ro" \
        -v "$SCRIPT_DIR/patches:/patches:ro" \
        -v "$SCRIPT_DIR:/out" \
        -v "$VOLUME:/work" \
        "$IMAGE" bash -euc '
			rm -rf /work/src
			cp -a /src /work/src
			cd /work/src/jni

			patch -p1 --batch --forward \
				< /patches/ksu_susfs-2.4.0-glibc.patch

			aarch64-linux-gnu-gcc \
				-static -O2 -s \
				-DPATH_MAX=4096 \
				-fstack-protector-strong -D_FORTIFY_SOURCE=2 \
				-ffunction-sections -fdata-sections -Wl,--gc-sections \
				-I /compat -I includes \
				-o /out/ksu_susfs.new \
				main.c susfs_utils.c features/*.c

			chmod 0755 /out/ksu_susfs.new

			readelf -h /out/ksu_susfs.new | grep -q "Machine:.*AArch64"
			if readelf -d /out/ksu_susfs.new 2>/dev/null | grep -q NEEDED; then
				echo "error: binary is dynamically linked" >&2
				exit 1
			fi

			rm -rf /work/src
		'
}

verify_binary_checksum() {
    local expected
    local actual

    [ -f "$OUT_TMP" ] || die "build produced no binary"
    [ -f "$SHA_FILE" ] || die "missing checksum file: $SHA_FILE"
    expected="$(awk '{print $1}' "$SHA_FILE")"
    actual="$(sha256_of "$OUT_TMP")"
    [ "$expected" = "$actual" ] ||
        die "checksum mismatch for $OUT_TMP: expected $expected, got $actual"
    echo "[*] checksum verified: $actual"
}

install_binary() {
    mv -f "$OUT_TMP" "$OUT_BIN"
}

report_binary_metadata() {
    local size
    local file_output
    [ -f "$OUT_BIN" ] || die "build produced no binary"

    size="$(stat -f%z "$OUT_BIN" 2>/dev/null || stat -c%s "$OUT_BIN")"

    if command -v file >/dev/null 2>&1; then
        file_output="$(file "$OUT_BIN")"
        case "$file_output" in
            *ELF*64-bit*LSB*aarch64*statically*linked*) ;;
            *) die "unexpected file type: $file_output" ;;
        esac
        echo "[*] $file_output"
    fi

    echo "[+] $OUT_BIN"
    echo "    size:   $size bytes"
    echo "    sha256: $(sha256_of "$OUT_BIN")"
}

main() {
    require_docker_image
    require_cross_compiler
    clone_sources_if_missing
    checkout_pinned_sources
    assert_sources_pinned
    build_in_container
    verify_binary_checksum
    install_binary
    report_binary_metadata
}

main "$@"
