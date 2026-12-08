#!/usr/bin/env bash
set -o errexit -o nounset -o pipefail
exec dots-cli hello-page-backup "$@"
