# dots-ocr: select a screen region, OCR it with tesseract, and copy the text
# to the Wayland clipboard (after end-4's screen-text grab).
geom=$(slurp 2>/dev/null) || exit 0
[ -n "$geom" ] || exit 0

tmp=$(mktemp --suffix=.png)
trap 'rm -f -- "$tmp"' EXIT

grim -g "$geom" "$tmp"
if ! command -v tesseract >/dev/null 2>&1; then
    notify-send -a dots-ocr -u critical "OCR unavailable" "tesseract is not installed"
    exit 1
fi

text=$(tesseract "$tmp" stdout -l "${DOTS_OCR_LANG:-eng}" --psm 6 2>/dev/null | sed -e 's/[[:space:]]*$//' | awk 'NF { p = 1 } p')
if [ -z "$text" ]; then
    notify-send -a dots-ocr -t 2000 "OCR" "No text recognized in selection"
    exit 0
fi

printf '%s' "$text" | wl-copy
preview=$(printf '%s' "$text" | tr '\n' ' ' | cut -c1-120)
notify-send -a dots-ocr -t 2500 "Copied text" "$preview"
