#!/bin/sh
# Builds a fat static library `libinfomapcluster.a` containing the InfoMap
# community-detection engine + the PhotoManager clustering wrapper
# (infomap_cluster.cpp). The result is placed in $BUILT_PRODUCTS_DIR so the
# app target can link it via OTHER_LDFLAGS.
#
# Runs as an Xcode Run Script build phase. Requires xcrun/clang++ (provided by
# Xcode). Cross-compiles for every arch in $ARCHS against the active SDK.
set -e

LIB_DIR="${SRCROOT}/iPhoneAgent/Photo/Clustering/InfoMapLib"
OUT="${BUILT_PRODUCTS_DIR}/libinfomapcluster.a"
mkdir -p "$(dirname "$OUT")"

SRCS="${LIB_DIR}/infomap_cluster.cpp $(find "${LIB_DIR}" -name '*.cpp' ! -name 'infomap_cluster.cpp')"

# Incremental build: skip if the .a is newer than all sources.
NEED=1
if [ -f "$OUT" ]; then
    NEED=0
    for f in $SRCS; do
        if [ "$f" -nt "$OUT" ]; then NEED=1; break; fi
    done
fi
if [ "$NEED" -eq 0 ]; then
    echo "infomapcluster: up to date"
    exit 0
fi

OBJ_DIR="${DERIVED_FILE_DIR}/infomapcluster_obj"
rm -rf "$OBJ_DIR"
mkdir -p "$OBJ_DIR"

LIPO_INPUTS=""
for arch in $ARCHS; do
    archobj="${OBJ_DIR}/${arch}"
    mkdir -p "$archobj"
    for f in $SRCS; do
        obj="${archobj}/$(basename "$f" .cpp).o"
        xcrun clang++ -c "$f" -o "$obj" \
            -arch "$arch" -isysroot "$SDKROOT" \
            -std=c++17 -O2 -Wno-unknown-pragmas \
            -I"${LIB_DIR}"
    done
    archlib="${OBJ_DIR}/libinfomap_${arch}.a"
    xcrun ar rcs "$archlib" "${archobj}"/*.o
    LIPO_INPUTS="$LIPO_INPUTS $archlib"
done

xcrun lipo -create $LIPO_INPUTS -output "$OUT"
echo "infomapcluster: built $OUT"
