#!/usr/bin/env bash
# Gói server + bản build web vào out/ để đưa lên Azure App Service (đặc tả 6.10.5).
# Chạy từ gốc repo, sau `pnpm build`. CI nén out/ thành zip; trên máy có thể chạy thử:
#   cd out && WEB_DIST="$PWD/web" DATABASE_URL=... node dist/index.js
set -euo pipefail

for f in apps/server/dist/index.js apps/web/dist/index.html; do
  if [ ! -f "$f" ]; then
    echo "Thiếu $f. Chạy pnpm build trước." >&2
    exit 1
  fi
done

# pnpm deploy (node-linker=hoisted) còn ghi thừa .bin vào apps/server/out; lần sau trên Windows
# không ghi đè được (EPERM) — dọn trước và sau.
rm -rf out apps/server/out
# pwd -W cho dạng D:/... trên Git Bash (pnpm chạy bằng node Windows không hiểu /d/...); Linux dùng pwd.
OUT="$(pwd -W 2>/dev/null || pwd)/out"
# node_modules phẳng, không symlink: zip deploy của App Service không giữ symlink.
pnpm --filter @ctln/server deploy --prod --config.node-linker=hoisted "$OUT"
rm -rf apps/server/out
cp -r apps/web/dist out/web

missing=0
for f in dist/index.js dist/db/migrations/0000_init.sql web/index.html \
  node_modules/sharp/package.json node_modules/@ctln/shared/package.json \
  node_modules/@ctln/art/package.json node_modules/fastify/package.json; do
  if [ ! -e "out/$f" ]; then
    echo "Gói thiếu out/$f" >&2
    missing=1
  fi
done
[ "$missing" -eq 0 ] || exit 1

# Trên Linux pnpm tạo .bin bằng symlink; server không cần lệnh trong .bin nên bỏ hẳn.
find out -type d -name .bin -prune -exec rm -rf {} +
# Symlink còn lại (nếu có): thay bằng bản chép thật.
find out -type l | while read -r link; do
  target=$(readlink -f "$link")
  rm "$link"
  cp -r "$target" "$link"
done

if [ -n "$(find out -type l | head -1)" ]; then
  echo "Gói còn symlink: $(find out -type l | head -1)" >&2
  exit 1
fi

# sharp cần bản biên dịch sẵn đúng hệ điều hành (@img/sharp-<os>-<arch>): nạp thử để chắc gói đủ.
if ! (cd out && node --input-type=module -e "await import('sharp')"); then
  echo "Gói không nạp được sharp (thiếu bản biên dịch cho $(uname -s)?)" >&2
  exit 1
fi

echo "Đã đóng gói vào out/ ($(du -sh out | cut -f1))"
