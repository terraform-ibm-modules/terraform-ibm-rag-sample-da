#!/usr/bin/env bash
set -e

source "$(dirname "${BASH_SOURCE[0]}")/orchestrate-utils.sh"

case "${1:-}" in
    create)
        apply_configuration create
        ;;
    update)
        apply_configuration update
        ;;
    read)
        read_configuration
        ;;
    delete)
        destroy_configuration
        ;;
    *)
        echo "Invalid lifecycle operation: ${1:-}" >&2
        exit 1
        ;;
esac
