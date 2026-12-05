#!/usr/bin/env bash
# Сжатие фото и видео с минимальной потерей качества.
# Использование: ./compress.sh файл1 [файл2 папка1 ...]

set -uo pipefail

OUT_DIR="/mnt/sdb1/.temp"

# ---- Настройки качества ----
JPEG_QUALITY=88 # 80-90 визуально почти без потерь
WEBP_QUALITY=88
VIDEO_CRF=23      # x265: 20 - почти без потерь, 23 - отлично, 26 - заметнее сжатие
VIDEO_PRESET=slow # медленнее = меньше размер при том же качестве
AUDIO_BITRATE=128k

# ---- Проверка зависимостей ----
if command -v magick >/dev/null 2>&1; then
    IM=(magick)
elif command -v convert >/dev/null 2>&1; then
    IM=(convert)
else
    IM=()
fi
command -v ffmpeg >/dev/null 2>&1 || {
    echo "Нужен ffmpeg"
    exit 1
}
command -v file >/dev/null 2>&1 || {
    echo "Нужна утилита file"
    exit 1
}

mkdir -p "$OUT_DIR" || {
    echo "Не могу создать $OUT_DIR"
    exit 1
}

size() { stat -c%s "$1"; }

finalize() {
    local src="$1" tmp="$2" dst="$3"
    if [[ ! -s "$tmp" ]]; then
        echo "  ✗ Ошибка обработки, пропуск"
        rm -f "$tmp"
        return 1
    fi
    local s_old s_new
    s_old=$(size "$src")
    s_new=$(size "$tmp")
    if ((s_new >= s_old)); then
        echo "  ⚠ Результат не меньше оригинала - копирую оригинал"
        rm -f "$tmp"
        cp -p -- "$src" "$OUT_DIR/$(basename -- "$src")"
    else
        touch -r "$src" "$tmp"
        mv -f -- "$tmp" "$dst"
        printf "  ✓ %s MB → %s MB (-%d%%)\n" \
            "$(awk "BEGIN{printf \"%.2f\", $s_old/1048576}")" \
            "$(awk "BEGIN{printf \"%.2f\", $s_new/1048576}")" \
            $((100 - s_new * 100 / s_old))
    fi
}

compress_image() {
    local src="$1" mime="$2"
    local base name ext dst tmp
    base=$(basename -- "$src")
    name="${base%.*}"
    ext="${base##*.}"

    if ((${#IM[@]} == 0)); then
        echo "  ✗ ImageMagick не установлен, фото пропущено"
        return 1
    fi

    case "$mime" in
    image/jpeg)
        dst="$OUT_DIR/$base"
        tmp="$OUT_DIR/.tmp_$base"
        "${IM[@]}" "$src" -auto-orient -quality "$JPEG_QUALITY" \
            -sampling-factor 4:2:0 -interlace Plane "$tmp"
        ;;
    image/png)
        dst="$OUT_DIR/$base"
        tmp="$OUT_DIR/.tmp_$base"
        if command -v oxipng >/dev/null 2>&1; then
            oxipng -o 4 --strip safe --out "$tmp" "$src" >/dev/null 2>&1
        else
            "${IM[@]}" "$src" -define png:compression-level=9 \
                -define png:compression-strategy=1 "$tmp"
        fi
        ;;
    image/webp)
        dst="$OUT_DIR/$base"
        tmp="$OUT_DIR/.tmp_$base"
        "${IM[@]}" "$src" -quality "$WEBP_QUALITY" "$tmp"
        ;;
    image/heic | image/heif)
        dst="$OUT_DIR/$name.jpg"
        tmp="$OUT_DIR/.tmp_$name.jpg"
        "${IM[@]}" "$src" -auto-orient -quality 88 -sampling-factor 4:2:0 "$tmp"
        ;;
    *)
        echo "  – Формат $mime не поддерживается, пропуск"
        return 0
        ;;
    esac
    finalize "$src" "$tmp" "$dst"
}

compress_video() {
    local src="$1"
    local base name dst tmp
    base=$(basename -- "$src")
    name="${base%.*}"
    dst="$OUT_DIR/$name.mp4"
    tmp="$OUT_DIR/.tmp_$name.mp4"

    ffmpeg -nostdin -hide_banner -loglevel error -stats -y -i "$src" \
        -map 0:v:0 -map '0:a?' \
        -c:v libx265 -crf "$VIDEO_CRF" -preset "$VIDEO_PRESET" \
        -pix_fmt yuv420p -tag:v hvc1 \
        -c:a aac -b:a "$AUDIO_BITRATE" \
        -map_metadata 0 -movflags +faststart \
        "$tmp"
    finalize "$src" "$tmp" "$dst"
}

process_file() {
    local f="$1" mime
    [[ -f "$f" ]] || return 0
    mime=$(file -b --mime-type -- "$f")
    echo "▶ $f ($mime)"

    case "$mime" in
    image/*) compress_image "$f" "$mime" ;;
    video/*) compress_video "$f" ;;
    *) echo "  – Не фото и не видео, пропуск" ;;
    esac
}

# ---- Основной цикл ----
if (($# == 0)); then
    echo "Использование: $0 файл|папка [...]"
    exit 1
fi

for arg in "$@"; do
    if [[ -d "$arg" ]]; then
        while IFS= read -r -d '' f; do
            process_file "$f"
        done < <(find "$arg" -type f -print0)
    else
        process_file "$arg"
    fi
done

echo "Готово. Результат в: $OUT_DIR"
