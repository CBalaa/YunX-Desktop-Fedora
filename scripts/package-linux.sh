#!/usr/bin/env bash
# Linux 打包（Phase 8）：jpackage app-image → tar.gz → RPM（手写 spec）。
#
# 全部在 Fedora 45 容器内执行；打包阶段需要解包/递归改权限，按 ADR-014 放宽 seccomp。
# 产物：build/dist/{yunx-desktop-<ver>-tar.gz, rpm 文件}；日志：build/logs/package-*.log。
#
# 注意：安装/卸载测试需要 root（本环境按约束不执行），RPM 只做静态校验（rpm -qlp/-qp）。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

YUNX_PODMAN_ARGS="--security-opt seccomp=unconfined" \
yunx_in_container bash -lc '
set -uo pipefail
cd /workdir
mkdir -p build/logs build/dist build/rpmbuild/SOURCES build/rpmbuild/SPECS build/rpmbuild/BUILD build/rpmbuild/RPMS
VERSION=$(head -1 version.txt | tr -d "[:space:]")
WM_CLASS_VALUE="${YUNX_WM_CLASS:-com-yunx-app-MainKt}"
STAGE="build/dist/yunx-desktop-${VERSION}"

echo "[package] app-image（jpackage createDistributable）…"
./gradlew --console=plain :desktop:createDistributable >build/logs/package-distributable.log 2>&1
APP_DIR=$(find desktop/build/compose/binaries/main/app -maxdepth 1 -mindepth 1 -type d 2>/dev/null | head -1)
if [ -z "$APP_DIR" ] || [ ! -d "$APP_DIR" ]; then
    echo "[package] 找不到 app-image；日志："
    tail -40 build/logs/package-distributable.log
    exit 1
fi
echo "[package] app-image: $APP_DIR ($(du -sh "$APP_DIR" | cut -f1))"

echo "[package] 组装 tar.gz 目录 …"
rm -rf "$STAGE"
mkdir -p "$STAGE/app"
cp -a "$APP_DIR/." "$STAGE/app/"
install -m755 scripts/yunxctl "$STAGE/yunxctl"
cp packaging/linux/yunx-desktop.desktop "$STAGE/"
cp packaging/linux/yunx-desktop.metainfo.xml "$STAGE/"
# Noctalia 插件源目录（可选增强；用户手动 source add 后才生效）
cp -a packaging/noctalia-plugin "$STAGE/noctalia-plugin"
if command -v magick >/dev/null 2>&1; then CONVERT=magick; else CONVERT=convert; fi
"$CONVERT" desktop/src/main/resources/icon.png -resize 256x256 "$STAGE/yunx-desktop-256.png"
"$CONVERT" desktop/src/main/resources/icon.png -resize 48x48 "$STAGE/yunx-desktop-48.png"
if [ -f LICENSE ]; then cp LICENSE "$STAGE/LICENSE"; else printf "AGPL-3.0-only\n" > "$STAGE/LICENSE"; fi
sed -i "s/__WM_CLASS__/${WM_CLASS_VALUE}/" "$STAGE/yunx-desktop.desktop"

TARBALL="build/dist/yunx-desktop-${VERSION}.tar.gz"
tar czf "$TARBALL" -C build/dist "yunx-desktop-${VERSION}"
echo "[package] tar.gz: $TARBALL ($(du -h "$TARBALL" | cut -f1))"

echo "[package] 构建 RPM …"
cp "$TARBALL" build/rpmbuild/SOURCES/
BUILD_DATE=$(date +"%a %b %d %Y")
sed -e "s/@VERSION@/${VERSION}/g" -e "s/@DATE@/${BUILD_DATE}/g" \
    packaging/linux/yunx-desktop.spec.in > build/rpmbuild/SPECS/yunx-desktop.spec
rpmbuild --define "_topdir $(pwd)/build/rpmbuild" -bb build/rpmbuild/SPECS/yunx-desktop.spec >build/logs/package-rpm.log 2>&1
RPM_FILE=$(ls build/rpmbuild/RPMS/x86_64/*.rpm 2>/dev/null | head -1)
if [ -z "$RPM_FILE" ]; then echo "[package] RPM 构建失败"; tail -40 build/logs/package-rpm.log; exit 1; fi
cp "$RPM_FILE" build/dist/
echo "[package] RPM: build/dist/$(basename "$RPM_FILE") ($(du -h "$RPM_FILE" | cut -f1))"

echo "[package] 静态校验 …"
desktop-file-validate "$STAGE/yunx-desktop.desktop" && echo "desktop-file-validate: OK"
appstreamcli validate "$STAGE/yunx-desktop.metainfo.xml" && echo "appstreamcli validate: OK"
echo "RPM 要求（Requires）:"
rpm -qp --requires "$RPM_FILE" 2>/dev/null | sort | head -40
echo "RPM 内容（%{_libdir}/%{name} + bin + desktop + icon + metainfo）:"
rpm -qlp "$RPM_FILE" | sed -n "1,15p"
rpm -qlp "$RPM_FILE" | wc -l

echo "[package] SHA256 …"
cd build/dist && sha256sum "yunx-desktop-${VERSION}.tar.gz" "$(basename "$RPM_FILE")"
'
echo "[yunx] 打包完成：build/dist/"
ls -l build/dist
