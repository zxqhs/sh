#!/usr/bin/env bash
# topng ФАЙЛ|ПАПКА...  — конвертирует картинки в PNG
dest="$HOME/.config/niri/folders/topng"
re='\.(jpe?g|webp|bmp|tiff?|gif|avif|heic)$'
im=$(command -v magick || command -v convert) || { echo "topng: нужен ImageMagick" >&2; exit 1; }
(($#)) || { echo "Использование: topng ФАЙЛ|ПАПКА..." >&2; exit 1; }
rc=0

# первый свободный путь: имя, имя_1, имя_2...
free() {
    local p=$1$2 i=1
    while [[ -e $p || -L $p ]]; do p=$1_$((i++))$2; done
    printf %s "$p"
}

convert_one() { # файл папка_назначения
    local name=${1##*/} out
    out=$(free "$2/${name%.*}" .png)
    # через stdin/stdout: спецсимволы в имени не путают ImageMagick; [0] = первый кадр
    if "$im" '-[0]' -auto-orient png:- < "$1" > "$out"; then
        echo "$1 -> $out"
    else
        rm -f -- "$out"; echo "topng: не удалось: $1" >&2; rc=1
    fi
}

mkdir -p -- "$dest" || exit 1
for src; do
    if [[ -d $src ]]; then
        files=()
        for f in "$src"/*; do [[ -f $f && ${f,,} =~ $re ]] && files+=("$f"); done
        ((${#files[@]})) || { echo "topng: нет картинок: $src" >&2; rc=1; continue; }
        dir=$(free "$dest/$(basename -- "$(realpath -- "$src")")" "")
        mkdir -- "$dir" || { rc=1; continue; }
        for f in "${files[@]}"; do convert_one "$f" "$dir"; done
    elif [[ -f $src && ${src,,} =~ $re ]]; then
        convert_one "$src" "$dest"
    else
        echo "topng: нет такого файла или формат не поддержан: $src" >&2; rc=1
    fi
done
exit $rc
