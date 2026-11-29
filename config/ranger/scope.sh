#!/usr/bin/env bash

set -o noclobber -o noglob -o nounset -o pipefail
IFS=$'\n'

FILE_PATH="${1}"
SAFE_PATH="${FILE_PATH}"
# prefix relative paths starting with `-` so tools without `--` don't parse them as flags
[[ "${SAFE_PATH}" == -* ]] && SAFE_PATH="./${SAFE_PATH}"
PV_WIDTH="${2}"
# shellcheck disable=SC2034  # part of the scope.sh calling convention
PV_HEIGHT="${3}"
IMAGE_CACHE_PATH="${4}"
PV_IMAGE_ENABLED="${5}"

FILE_EXTENSION="${FILE_PATH##*.}"
FILE_EXTENSION_LOWER=$(printf '%s\n' "${FILE_EXTENSION}" | tr '[:upper:]' '[:lower:]')

HIGHLIGHT_SIZE_MAX=262143
HIGHLIGHT_TABWIDTH=8
HIGHLIGHT_STYLE='pablo'
# shellcheck disable=SC2034  # option kept from upstream scope.sh; edit to taste
PYGMENTIZE_STYLE='autumn'

handle_extension() {
    case "${FILE_EXTENSION_LOWER}" in

        a|ace|alz|arc|arj|bz|bz2|cab|cpio|deb|gz|jar|lha|lz|lzh|lzma|lzo|\
        rpm|rz|t7z|tar|tbz|tbz2|tgz|tlz|txz|tZ|tzo|war|xpi|xz|Z|zip)
            atool --list -- "${FILE_PATH}" && exit 5
            bsdtar --list --file "${FILE_PATH}" && exit 5
            exit 1;;
        rar)

            unrar lt -p- -- "${FILE_PATH}" && exit 5
            exit 1;;
        7z)

            7z l -p -- "${FILE_PATH}" && exit 5
            exit 1;;

        pdf)

            pdftotext -l 10 -nopgbrk -q -- "${FILE_PATH}" - | fmt -w "${PV_WIDTH}" && exit 5
            mutool draw -F txt -i -- "${FILE_PATH}" 1-10 | fmt -w "${PV_WIDTH}" && exit 5
            exiftool -- "${SAFE_PATH}" && exit 5
            exit 1;;

        torrent)
            transmission-show -- "${FILE_PATH}" && exit 5
            exit 1;;

        odt|ods|odp|sxw)

            odt2txt -- "${SAFE_PATH}" && exit 5
            exit 1;;

        htm|html|xhtml)

            w3m -dump -- "${SAFE_PATH}" && exit 5
            lynx -dump -- "${FILE_PATH}" && exit 5
            elinks -dump "${SAFE_PATH}" && exit 5
            ;;
    esac
}

handle_image() {
    local mimetype="${1}"
    case "${mimetype}" in

        image/*)
            local orientation
            orientation="$( identify -format '%[EXIF:Orientation]\n' -- "${FILE_PATH}" )"

            if [[ -n "$orientation" && "$orientation" != 1 ]]; then

                convert -- "${FILE_PATH}" -auto-orient "${IMAGE_CACHE_PATH}" && exit 6
            fi

            exit 7;;

    esac
}

handle_mime() {
    local mimetype="${1}"
    case "${mimetype}" in

        text/* | */xml)

            if [[ "$( stat --printf='%s' -- "${FILE_PATH}" )" -gt "${HIGHLIGHT_SIZE_MAX}" ]]; then
                exit 2
            fi
            if [[ "$( tput colors )" -ge 256 ]]; then
                local pygmentize_format='terminal256'
                local highlight_format='xterm256'
            else
                # shellcheck disable=SC2034  # kept from upstream scope.sh
                local pygmentize_format='terminal'
                local highlight_format='ansi'
            fi
            highlight --replace-tabs="${HIGHLIGHT_TABWIDTH}" --out-format="${highlight_format}" \
                --style="${HIGHLIGHT_STYLE}" --force -- "${FILE_PATH}" && exit 5

            exit 2;;

        image/*)

            exiftool -- "${SAFE_PATH}" && exit 5
            exit 1;;

        video/* | audio/*)
            mediainfo -- "${SAFE_PATH}" && exit 5
            exiftool -- "${SAFE_PATH}" && exit 5
            exit 1;;
    esac
}

handle_fallback() {
    printf '%s\n' '----- File Type Classification -----' && file --dereference --brief -- "${FILE_PATH}" && exit 5
    exit 1
}

MIMETYPE="$( file --dereference --brief --mime-type -- "${FILE_PATH}" )"
if [[ "${PV_IMAGE_ENABLED}" == 'True' ]]; then
    handle_image "${MIMETYPE}"
fi
handle_extension
handle_mime "${MIMETYPE}"
handle_fallback

exit 1
