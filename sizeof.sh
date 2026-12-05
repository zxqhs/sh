#!/usr/bin/env bash
p=${*:-.}
b=$(du -sb -- "$p") || exit 1
b=${b%%$'\t'*}
echo "$(numfmt --to=iec --format=%.2f "$b")  ($(echo "$b" | sed -E ':a;s/([0-9])([0-9]{3})($|[^0-9])/\1 \2\3/;ta') байт)"
