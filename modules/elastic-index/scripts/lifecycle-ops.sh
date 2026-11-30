#!/usr/bin/env bash
set -e

source "$(dirname "${BASH_SOURCE[0]}")/elastic-index-utils.sh"

case "${1:-}" in
    create)
        create_index_entries
        ;;
    read)
        read_index_entries
        ;;
    delete)
        delete_index_entries
        ;;
    *)
        echo "Invalid lifecycle operation: ${1:-}" >&2
        exit 1
        ;;
esac
