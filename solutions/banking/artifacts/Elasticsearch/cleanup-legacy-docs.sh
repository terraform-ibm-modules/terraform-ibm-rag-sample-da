#!/usr/bin/env bash
set -euo pipefail

# Cleans up legacy Elasticsearch documents that lack the 'managed_by' marker.
#
# Environment variables:
#   ELASTIC_URL        - e.g. https://<elastic-host>:<port>
#   ELASTIC_USERNAME   - e.g. wx_orch_db_user
#   ELASTIC_INDEX_NAME - e.g. sample-rag-app-content
#   ELASTIC_PASSWORD   - (optional) will prompt if not set

ACTION="${1:-}"
FILE="${2:-legacy-docs.tsv}"
CACERT_ARG=()
[[ -f ca.pem ]] && CACERT_ARG=(--cacert ca.pem)

if [[ "$ACTION" != "list" && "$ACTION" != "delete" ]]; then
    echo "Usage: $0 <list|delete> [file.tsv]" >&2
    exit 1
fi

if [[ -z "${ELASTIC_PASSWORD:-}" ]]; then #pragma: allowlist secret
    read -rsp "Enter Elasticsearch password: " ELASTIC_PASSWORD #pragma: allowlist secret
    echo
fi

es() {
    curl -sS "${CACERT_ARG[@]}" \
        --config <(printf 'user = "%s:%s"\n' "$ELASTIC_USERNAME" "$ELASTIC_PASSWORD") \
        -H "Content-Type: application/json" "$@"
}

if [[ "$ACTION" == "list" ]]; then
    echo "Scanning '$ELASTIC_INDEX_NAME' for unmarked documents..."
    : > "$FILE"
    from=0
    while :; do
        page=$(es "$ELASTIC_URL/$ELASTIC_INDEX_NAME/_search" -d "{\"from\": $from, \"size\": 100, \"sort\": [\"_doc\"], \"_source\": [\"source\", \"title\"], \"query\": {\"bool\": {\"must_not\": [{\"exists\": {\"field\": \"managed_by\"}}]}}}")
        n=$(jq '.hits.hits | length' <<< "$page")
        [[ "$n" -gt 0 ]] || break
        jq -r '.hits.hits[] | [._id, ._source.source, ._source.title] | @tsv' <<< "$page" >> "$FILE"
        from=$((from + n))
    done
    echo "Saved $(wc -l < "$FILE" | tr -d ' ') document(s) to $FILE."
    echo "Review $FILE and remove any lines you want to keep before running '$0 delete'."

elif [[ "$ACTION" == "delete" ]]; then
    [[ -f "$FILE" ]] || { echo "File $FILE not found. Run '$0 list' first." >&2; exit 1; }
    echo "Deleting documents in $FILE from '$ELASTIC_INDEX_NAME'..."
    res=$(jq -Rn '[inputs | split("\t")[0]] | {query: {bool: {filter: [{ids: {values: .}}], must_not: [{exists: {field: "managed_by"}}]}}}' < "$FILE" \
        | es -X POST "$ELASTIC_URL/$ELASTIC_INDEX_NAME/_delete_by_query?conflicts=proceed&refresh=true" --data-binary @-)
    echo "Deleted $(jq -r '.deleted // 0' <<< "$res") document(s)."
fi
