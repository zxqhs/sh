#!/usr/bin/env bash
# Сжатие фото и видео с минимальной потерей качества.
# Использование: ./compress.sh файл1 [файл2 папка1 ...]
# Фото → WebP, видео → AV1. Нужны: ffmpeg (с libsvtav1), cwebp, ImageMagick, file.

set -uo pipefail

OUT_DIR="/mnt/sdb1/.temp"

# ---- Настройки качества ----
WEBP_QUALITY=82 # JPEG → WebP: выше = лучше и больше
VIDEO_CRF=32    # SVT-AV1: 28 - лучше качество, 35 - меньше размер
VIDEO_PRESET=6  # 0-13, меньше = медленнее и компактнее
AUDIO_BITRATE=128k

# ---- Проверка зависимостей ----
if command -v magick >/dev/null 2>&1; then
    IM=(magick)
elif command -v convert >/dev/null 2>&1; then
    IM=(convert)
else
    IM=()
fi
for dep in ffmpeg file cwebp; do
    command -v "$dep" >/dev/null 2>&1 || {
        echo "Нужна утилита $dep (cwebp - пакет webp или libwebp)"
        exit 1
    }
done
[[ $(ffmpeg -hide_banner -encoders 2>/dev/null) == *libsvtav1* ]] || {
    echo "Нужен ffmpeg с libsvtav1"
    exit 1
}

mkdir -p "$OUT_DIR" || {
    echo "Не могу создать $OUT_DIR"
    exit 1
}

size() { stat -c%s "$1"; }

# свободное имя: a.webp, a_1.webp ... (a.jpg и a.png не должны затирать друг друга)
free_name() {
    local p="$1" n=1
    while [[ -e "$p" ]]; do
        p="${1%.*}_$((n++)).${1##*.}"
    done
    printf '%s' "$p"
}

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
        cp -p -- "$src" "$(free_name "$OUT_DIR/$(basename -- "$src")")"
    else
        touch -r "$src" "$tmp"
        mv -- "$tmp" "$(free_name "$dst")"
        printf "  ✓ %s MB → %s MB (-%d%%)\n" \
            "$(awk "BEGIN{printf \"%.2f\", $s_old/1048576}")" \
            "$(awk "BEGIN{printf \"%.2f\", $s_new/1048576}")" \
            $((100 - s_new * 100 / s_old))
    fi
}

compress_image() {
    local src="$1" mime="$2"
    local base name dst tmp
    base=$(basename -- "$src")
    name="${base%.*}"
    dst="$OUT_DIR/$name.webp"
    tmp="$OUT_DIR/.tmp_$name.webp"
    rm -f "$tmp"

    case "$mime" in
    image/png)
        cwebp -quiet -lossless -z 9 -exact -metadata all -o "$tmp" -- "$src" || rm -f "$tmp"
        ;;
    image/jpeg | image/heic | image/heif)
        if ((${#IM[@]} == 0)); then
            echo "  ✗ ImageMagick не установлен, фото пропущено"
            return 1
        fi
        # IM только поворачивает по EXIF; качеством управляет cwebp
        # (часть сборок ImageMagick 6 молча игнорирует -quality для WebP)
        "${IM[@]}" "$src" -auto-orient -quality 100 -sampling-factor 4:4:4 jpg:- |
            cwebp -quiet -q "$WEBP_QUALITY" -m 6 -sharp_yuv -metadata all -o "$tmp" -- - ||
            rm -f "$tmp"
        ;;
    image/webp)
        # повторное lossy-сжатие портит качество ради мелочи
        cp -p -- "$src" "$(free_name "$OUT_DIR/$base")"
        echo "  – Уже WebP, копирую как есть"
        return 0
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
        -c:v libsvtav1 -crf "$VIDEO_CRF" -preset "$VIDEO_PRESET" \
        -pix_fmt yuv420p \
        -c:a aac -b:a "$AUDIO_BITRATE" \
        -map_metadata 0 -movflags +faststart \
        "$tmp" || rm -f "$tmp" # обрезанный файл не должен сойти за результат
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
