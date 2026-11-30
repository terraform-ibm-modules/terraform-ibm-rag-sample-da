#!/usr/bin/env bash

function create_index() {
    local OUTPUT
    # Skip -f
    OUTPUT=$(curl -LsS --connect-timeout 30 --max-time 300 -X PUT --location "$ELASTIC_URL/$ELASTIC_INDEX_NAME" \
    --config <(printf 'header = "Authorization: Basic %s"\n' "$ELASTIC_AUTH_BASE64") \
    --header "Accept: application/json" \
    --cacert <(cat <<< "$ELASTIC_CACERT" | base64 -d) )
    check_error "$OUTPUT"
    # Read index attributes
    get_index "$ELASTIC_INDEX_NAME"
}

function read_index() {
    IN=$(cat)
    local existing_index_name
    existing_index_name="$(echo "$IN" | jq -r '.index_name')"
    if [[ -z "$existing_index_name" ]]; then
        exit 0
    fi
    get_index "$existing_index_name"
}

function get_index() {
    local existing_index_name
    existing_index_name=$1
    local OUTPUT
    OUTPUT=$(curl -LsS --connect-timeout 30 --max-time 300 -X GET --location "${ELASTIC_URL}/$existing_index_name" \
    --config <(printf 'header = "Authorization: Basic %s"\n' "$ELASTIC_AUTH_BASE64") \
    --cacert <(cat <<< "$ELASTIC_CACERT" | base64 -d) \
    --header "Accept: application/json"  )
    check_error "$OUTPUT"
    echo "$OUTPUT" | jq '. | to_entries[] | select( .value.aliases != null )' | jq -S --arg instance_id "$ELASTIC_INSTANCE_ID" '{"instance_id": $instance_id, "index_name": .key, "id": .value.settings.index.uuid}'
}


function delete_index() {
    IN=$(cat)
    local existing_index_name
    existing_index_name=$(echo "$IN" | jq -r '.index_name')
    if [[ -z "$existing_index_name" ]]; then
        exit 0
    fi
    local OUTPUT
    OUTPUT=$(curl -LsS --connect-timeout 30 --max-time 300 -X DELETE --location "$ELASTIC_URL/$existing_index_name" \
    --config <(printf 'header = "Authorization: Basic %s"\n' "$ELASTIC_AUTH_BASE64") \
    --header "Accept: application/json" \
    --cacert <(cat <<< "$ELASTIC_CACERT" | base64 -d) )
    check_error "$OUTPUT"
    echo "$OUTPUT" | jq '. | select( .acknowledged == true )'
}

# Documents uploaded by this module carry this marker, and have deterministic IDs.
# The count and the removal only apply to them, so documents added by someone else to the same index are never counted or deleted.
MANAGED_BY_FIELD="managed_by"
MANAGED_BY_VALUE="rag-sample-da"
MANAGED_ID_PREFIX="rag-sample-da-"

# Calls the Elasticsearch API
# Usage: elastic_request METHOD PATH [JSON body]
function elastic_request() {
    local method=$1
    local path=$2
    local body=${3:-}
    local body_args=()
    if [[ -n "$body" ]]; then
        body_args=(--header "Content-Type: application/json" --data "$body")
    fi
    curl -LsS --connect-timeout 30 --max-time 300 -X "$method" --location "$ELASTIC_URL/$path" \
        --config <(printf 'header = "Authorization: Basic %s"\n' "$ELASTIC_AUTH_BASE64") \
        --header "Accept: application/json" \
        "${body_args[@]}" \
        --cacert <(cat <<< "$ELASTIC_CACERT" | base64 -d)
}

# Query that selects the documents uploaded by this module
function managed_query() {
    jq -nc --arg field "$MANAGED_BY_FIELD" --arg value "$MANAGED_BY_VALUE" '{"query": {"term": {($field): $value}}}'
}

# Removes the copies of the sample entries uploaded by previous releases of this module, which have no marker
# and random IDs, so that they are not duplicated by the upload below.
# A document is removed only if it has no marker and the same short text values as a sample entry.
# Documents that were added by someone else are not touched.
function remove_unmarked_sample_entries() {
    local query
    query=$(jq -c --arg field "$MANAGED_BY_FIELD" \
        '{"query": {"bool": {
            "must_not": [{"exists": {"field": $field}}],
            "should": [.[] | {"bool": {"filter": [to_entries[] | select((.value | type) == "string" and (.value | length) <= 256) | {"term": {(.key + ".keyword"): .value}}]}}],
            "minimum_should_match": 1}}}' < "$ELASTIC_ENTRIES_FILE")
    local OUTPUT
    OUTPUT=$(elastic_request POST "$ELASTIC_INDEX_NAME/_delete_by_query?conflicts=proceed&refresh=true" "$query")
    check_error "$OUTPUT"
    if [[ ! $(echo "$OUTPUT" | jq -r '.failures | length') == "0" ]]; then
        echo "$OUTPUT"
        exit 1
    fi
}

function create_index_entries() {
    local OUTPUT

    remove_unmarked_sample_entries

    # The documents have deterministic IDs, so uploading them again replaces them instead of adding duplicates
    OUTPUT=$(curl -LsS --connect-timeout 30 --max-time 300 -X POST --location "$ELASTIC_URL/$ELASTIC_INDEX_NAME/_bulk?refresh=wait_for" \
    --config <(printf 'header = "Authorization: Basic %s"\n' "$ELASTIC_AUTH_BASE64") \
    --header "Content-Type: application/json" \
    --header "Accept: application/json" \
    --data-binary @<(jq -r --arg field "$MANAGED_BY_FIELD" --arg value "$MANAGED_BY_VALUE" --arg prefix "$MANAGED_ID_PREFIX" \
        'to_entries[] | ({"index": {"_id": ($prefix + (.key | tostring))}} | tojson), (.value + {($field): $value} | tojson)' < "$ELASTIC_ENTRIES_FILE") \
    --cacert <(cat <<< "$ELASTIC_CACERT" | base64 -d)
     )
    check_error "$OUTPUT"
    if [[ $(echo "$OUTPUT" | jq -r '. | .errors') == "true" ]]; then
        echo "$OUTPUT" | jq '[.items[] | select( .index?.error != null ) | .index]'
        exit 1
    fi
    # Count the managed documents (not the whole index) so that the value is the same one read_index_entries reports
    read_index_entries
}

# Reports the number of the sample entries uploaded by this module in the index, in the same format as create_index_entries.
# Used as the shell_script "read" command so that state matches reality (no false drift) when entries
# are added to the index by someone else, while a real change (sample entries removed or added) is detected.
function read_index_entries() {
    local OUTPUT

    OUTPUT=$(elastic_request POST "$ELASTIC_INDEX_NAME/_count" "$(managed_query)")
    check_error "$OUTPUT" "index_not_found_exception"
    if [[ $(echo "$OUTPUT" | jq -r '.error?.type') == "index_not_found_exception" ]]; then
        echo '{ "count": 0 }'
        exit 0
    fi
    echo "$OUTPUT" | jq '{ "count": .count }'
}

# Deletes only the documents uploaded by this module
function delete_index_entries() {
    local OUTPUT

    OUTPUT=$(elastic_request POST "$ELASTIC_INDEX_NAME/_delete_by_query?conflicts=proceed&refresh=true" "$(managed_query)")
    check_error "$OUTPUT" "index_not_found_exception"
    if [[ $(echo "$OUTPUT" | jq -r '.error?.type') == "index_not_found_exception" ]]; then
        echo "Index already deleted"
        exit 0
    fi

    if [[ ! $(echo "$OUTPUT" | jq -r '. | .failures | length') == "0" ]]; then
        echo "$OUTPUT"
        exit 1
    fi
}

function check_error() {
    status=$?
    if [ $status -ne 0 ]; then
        echo "API call returned an error code $status"
        echo "$1"
        exit 1
    fi

    local error
    local ignore_error_type
    ignore_error_type="${2:-none}"
    error=$(echo "$1" | jq --arg ignore "$ignore_error_type" '.error | select(.type != $ignore)')
    if [[ -n "$error" && ! "$error" == "null" ]]; then
        echo "$error" | jq
        exit 1
    fi
}
