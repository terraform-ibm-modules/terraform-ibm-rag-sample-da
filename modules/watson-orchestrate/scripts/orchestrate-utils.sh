#!/usr/bin/env bash

# Helpers to configure a watsonx Orchestrate agent, optionally with a knowledge base on an Elasticsearch index.
# They use the watsonx Orchestrate REST API (the same API the orchestrate ADK CLI uses) with an IAM bearer token.
#
# Ownership: the IDs of the resources created by this module are returned as the output of the shell_script
# resource, and the provider passes them back on stdin to the update, read and delete commands.
# Those commands work with the stored IDs only, so a resource that has the same name but was not created
# by this deployment is never modified or deleted. When a resource with the expected name exists at creation
# time, it is only adopted if its description carries the marker of this deployment (it is a leftover of an
# interrupted run). Anything else fails with a naming conflict.
#
# Expected environment:
#   ORCHESTRATE_API_URL  - https://api.<region>.watson-orchestrate.cloud.ibm.com/instances/<guid>/v1/orchestrate
#   IBMCLOUD_API_KEY     - API key used to get the IAM token
#   DEPLOYMENT_ID        - unique ID of this deployment, used to mark the resources created by it
#   AGENT_NAME           - name of the agent
#   AGENT_SPEC           - JSON with the agent description, instructions and optional llm
#   USE_KNOWLEDGE_BASE   - "true" to create the connection and the knowledge base on the Elasticsearch index
# and, when USE_KNOWLEDGE_BASE is "true":
#   CONNECTION_APP_ID    - app ID of the connection that holds the Elasticsearch credentials
#   KNOWLEDGE_BASE_NAME  - name of the knowledge base
#   KNOWLEDGE_BASE_SPEC  - JSON with the knowledge base description and conversational search settings
#   ELASTIC_URL, ELASTIC_USERNAME, ELASTIC_PASSWORD, ELASTIC_INDEX_NAME, ELASTIC_CACERT (base64)
#   ELASTIC_FIELD_MAPPING - JSON that maps the index fields to the title, body and url of the search results

WORKSPACE_ID="00000000-0000-0000-0000-000000000001" # default workspace of the instance
OWNER_MARKER="Managed by terraform-ibm-rag-sample-da, deployment ${DEPLOYMENT_ID}"

TOKEN=""
HTTP_CODE=""
BODY=""
RESOLVED_ID=""

# IDs of the managed resources (the output of the shell_script resource)
AGENT_ID=""
AGENT_ENVIRONMENT_ID=""
KNOWLEDGE_BASE_ID=""
CONNECTION_ID=""

# Resources created by the current run, removed again if the run fails
CREATED_AGENT=""
CREATED_KNOWLEDGE_BASE=""
CREATED_CONNECTION=""

function fail() {
    echo "$1" >&2
    exit 1
}

function use_knowledge_base() {
    [[ "$USE_KNOWLEDGE_BASE" == "true" ]]
}

# Gets an IAM token. With the argument "soft" it returns 1 instead of failing when the token can not be obtained.
function get_token() {
    TOKEN=$(curl -fLsS -X POST 'https://iam.cloud.ibm.com/identity/token' \
        --max-time 60 \
        -H 'Content-Type: application/x-www-form-urlencoded' \
        -d "grant_type=urn:ibm:params:oauth:grant-type:apikey&apikey=$IBMCLOUD_API_KEY" | jq -r '.access_token')
    if [[ -z "$TOKEN" || "$TOKEN" == "null" ]]; then
        if [[ "${1:-}" == "soft" ]]; then
            return 1
        fi
        fail "Unable to get an IAM token"
    fi
}

# Calls the watsonx Orchestrate API and sets HTTP_CODE and BODY.
# Usage: api METHOD PATH [extra curl arguments]
function api() {
    local method=$1
    local path=$2
    shift 2
    local retry=()
    if [[ "$method" == "GET" ]]; then
        retry=(--retry 3)
    fi
    local out
    out=$(mktemp)
    HTTP_CODE=$(curl -LsS -X "$method" "${ORCHESTRATE_API_URL}${path}" \
        --max-time 120 "${retry[@]}" \
        --header "Authorization: Bearer $TOKEN" \
        --output "$out" --write-out '%{http_code}' "$@") || {
        rm -f "$out"
        fail "Request $method $path failed"
    }
    BODY=$(cat "$out")
    rm -f "$out"
}

# Fails unless HTTP_CODE is one of the given codes
function expect() {
    local what=$1
    shift
    local code
    for code in "$@"; do
        if [[ "$HTTP_CODE" == "$code" ]]; then
            return 0
        fi
    done
    fail "$what failed with HTTP $HTTP_CODE: $(echo "$BODY" | jq -rc '.detail // .message // .error // empty' 2>/dev/null | head -c 500)"
}

# Fails unless the last response body is valid JSON
function expect_json() {
    if ! jq -e . <<< "$BODY" > /dev/null 2>&1; then
        fail "$1: unexpected response from the watsonx Orchestrate API"
    fi
}

function json_post() {
    api "$1" "$2" --header 'Content-Type: application/json' --data @-
}

# Returns 0 when the resource exists (HTTP 200) and 1 when the response is one of the given "does not exist" codes.
# Any other response (for example an authentication error) fails.
# Usage: resource_exists PATH [missing HTTP codes]
function resource_exists() {
    local path=$1
    shift
    api GET "$path"
    if [[ "$HTTP_CODE" == "200" ]]; then
        return 0
    fi
    local code
    for code in "$@"; do
        if [[ "$HTTP_CODE" == "$code" ]]; then
            return 1
        fi
    done
    expect "Get $path" 200
}

# Reads the IDs of the managed resources from the output of the previous run, which the provider passes on stdin
function read_state() {
    local state
    state=$(cat)
    AGENT_ID=$(jq -r '.agent_id // empty' <<< "$state")
    AGENT_ENVIRONMENT_ID=$(jq -r '.agent_environment_id // empty' <<< "$state")
    KNOWLEDGE_BASE_ID=$(jq -r '.knowledge_base_id // empty' <<< "$state")
    CONNECTION_ID=$(jq -r '.connection_id // empty' <<< "$state")
    local stored_app_id
    stored_app_id=$(jq -r '.connection_app_id // empty' <<< "$state")
    if [[ -n "$stored_app_id" ]]; then
        CONNECTION_APP_ID=$stored_app_id
    fi
}

function print_output() {
    jq -nS --arg agent_id "$AGENT_ID" --arg agent_environment_id "$AGENT_ENVIRONMENT_ID" \
        --arg knowledge_base_id "$KNOWLEDGE_BASE_ID" --arg connection_id "$CONNECTION_ID" \
        --arg connection_app_id "${CONNECTION_APP_ID:-}" --arg drift "${1:-}" \
        '{"agent_id": $agent_id, "agent_environment_id": $agent_environment_id, "knowledge_base_id": $knowledge_base_id,
          "connection_id": $connection_id, "connection_app_id": $connection_app_id}
          + (if $drift == "" then {} else {"drift": $drift} end)'
}

##############################################################################
# Ownership of the resources
##############################################################################

function find_id_by_name() {
    # $1 - API collection (agents, knowledge-bases), $2 - name
    api GET "/$1?names=$2&include_hidden=true&workspace_id=$WORKSPACE_ID&include=global"
    expect "Get $1" 200
    echo "$BODY" | jq -r --arg name "$2" 'if type == "array" then . else [] end | map(select(.name == $name)) | .[0].id // empty'
}

# Succeeds when the resource carries the marker of this deployment in its description.
# Leaves the resource in BODY.
function has_owner_marker() {
    # $1 - API collection, $2 - ID
    api GET "/$1/$2"
    expect "Get $1/$2" 200
    jq -e --arg marker "$OWNER_MARKER" '(.description // "") | endswith(" [" + $marker + "]")' <<< "$BODY" > /dev/null
}

# Decides which agent or knowledge base to update. Sets RESOLVED_ID to its ID, or to an empty string when it has to be created.
# 1. The resource stored in the state is used. If it no longer exists, it is created again.
# 2. A resource with the same name is used only if it was left by an interrupted run of this deployment.
# 3. Any other resource with the same name is a conflict.
function resolve_resource() {
    # $1 - API collection, $2 - name, $3 - ID stored in the state (may be empty)
    local collection=$1
    local name=$2
    local stored_id=$3
    local found_id
    RESOLVED_ID=""
    if [[ -n "$stored_id" ]]; then
        if resource_exists "/$collection/$stored_id" 404; then
            RESOLVED_ID=$stored_id
            return 0
        fi
        echo "Warning: $collection/$stored_id from the state no longer exists, it is created again" >&2
    fi
    found_id=$(find_id_by_name "$collection" "$name")
    if [[ -z "$found_id" ]]; then
        return 0
    fi
    if has_owner_marker "$collection" "$found_id"; then
        echo "Using $collection/$found_id, left by an interrupted run of this deployment" >&2
        RESOLVED_ID=$found_id
        return 0
    fi
    fail "A resource named '$name' ($collection/$found_id) already exists in the watsonx Orchestrate instance and was not created by this deployment. Delete or rename it, or deploy with a different prefix"
}

##############################################################################
# Connection with the Elasticsearch credentials
##############################################################################

# Prints the connection ID of the app, or nothing when the connection does not exist
function get_connection_id() {
    api GET "/connections/applications?app_id=$1"
    if [[ "$HTTP_CODE" == "404" ]]; then
        return 0
    fi
    expect "Get connection" 200
    jq -r '.connection_id // empty' <<< "$BODY"
}

# Succeeds when the connection is used by the knowledge base of this deployment: the one stored in the state or,
# for a leftover of an interrupted run, the one with the same name and the marker of this deployment.
function connection_belongs_to_deployment() {
    # $1 - ID of the existing connection
    local kb_id=$KNOWLEDGE_BASE_ID
    if [[ -z "$kb_id" ]] || ! resource_exists "/knowledge-bases/$kb_id" 404; then
        kb_id=$(find_id_by_name knowledge-bases "$KNOWLEDGE_BASE_NAME")
        if [[ -z "$kb_id" ]] || ! has_owner_marker knowledge-bases "$kb_id"; then
            return 1
        fi
    fi
    jq -e --arg id "$1" '.conversational_search_tool.index_config[0].connection_id == $id' <<< "$BODY" > /dev/null
}

# Creates or updates the configuration and the credentials of the connection for one environment.
# The draft and the live environments are configured separately, and the agent in the live environment
# (the one used by the embedded web chat) uses the live configuration.
function configure_connection_environment() {
    local environment=$1
    local config
    config=$(jq -nc --arg app "$CONNECTION_APP_ID" --arg env "$environment" --arg url "$ELASTIC_URL" \
        '{app_id: $app, environment: $env, preference: "team", security_scheme: "basic_auth", sso: false, server_url: $url}')
    if resource_exists "/connections/applications/$CONNECTION_APP_ID/configurations/$environment" 404; then
        json_post PATCH "/connections/applications/$CONNECTION_APP_ID/configurations/$environment" <<< "$config"
        expect "Update $environment connection configuration" 200 201 204
    else
        json_post POST "/connections/applications/$CONNECTION_APP_ID/configurations" <<< "$config"
        expect "Create $environment connection configuration" 200 201
    fi

    # The credentials are passed to curl on stdin to keep them out of the process list
    local credentials_request
    credentials_request=$(jq -nc --arg username "$ELASTIC_USERNAME" --arg password "$ELASTIC_PASSWORD" --arg cert "$(base64 -d <<< "$ELASTIC_CACERT")" \
        '{runtime_credentials: {username: $username, password: $password, server_cert: $cert}}')
    # The API answers 400 when the credentials were not entered yet
    if resource_exists "/connections/applications/runtime_credentials?app_id=$CONNECTION_APP_ID&env=$environment" 400 404; then
        json_post PATCH "/connections/applications/$CONNECTION_APP_ID/configs/$environment/runtime_credentials" <<< "$credentials_request"
        expect "Update $environment connection credentials" 200 201 204
    else
        json_post POST "/connections/applications/$CONNECTION_APP_ID/configs/$environment/runtime_credentials" <<< "$credentials_request"
        expect "Create $environment connection credentials" 200 201
    fi
}

function ensure_connection() {
    local found_id
    found_id=$(get_connection_id "$CONNECTION_APP_ID")
    if [[ -n "$found_id" && "$found_id" == "$CONNECTION_ID" ]]; then
        : # The connection from the state
    elif [[ -z "$found_id" ]]; then
        json_post POST /connections/applications <<< "$(jq -nc --arg app "$CONNECTION_APP_ID" '{app_id: $app}')"
        expect "Create connection" 200 201
        CREATED_CONNECTION=true
        CONNECTION_ID=$(get_connection_id "$CONNECTION_APP_ID")
    elif connection_belongs_to_deployment "$found_id"; then
        echo "Using the connection '$CONNECTION_APP_ID', left by an interrupted run of this deployment" >&2
        CONNECTION_ID=$found_id
    else
        fail "A connection with the app ID '$CONNECTION_APP_ID' already exists in the watsonx Orchestrate instance and was not created by this deployment. Delete it or deploy with a different prefix"
    fi
    if [[ -z "$CONNECTION_ID" ]]; then
        fail "Unable to get the connection ID"
    fi

    configure_connection_environment draft
    configure_connection_environment live
}

##############################################################################
# Knowledge base
##############################################################################

function ensure_knowledge_base() {
    # Verify Orchestrate can reach Elasticsearch with the credentials before creating the knowledge base
    json_post POST /knowledge-bases/validate-creds <<< "$(jq -nc --arg id "$CONNECTION_ID" --arg url "$ELASTIC_URL" \
        '{connection_id: $id, connection_type: "elastic_search", vector_index_type: "elastic_search", url: $url}')"
    expect "Validate Elasticsearch connection" 200

    local spec
    spec=$(jq -c --arg name "$KNOWLEDGE_BASE_NAME" --arg app "$CONNECTION_APP_ID" --arg id "$CONNECTION_ID" \
        --arg url "$ELASTIC_URL" --arg index "$ELASTIC_INDEX_NAME" --arg workspace "$WORKSPACE_ID" --arg marker "$OWNER_MARKER" \
        --argjson mapping "$ELASTIC_FIELD_MAPPING" \
        '{spec_version: "v1", kind: "knowledge_base", name: $name, description: ((.description // "") + " [" + $marker + "]"),
          conversational_search_tool: (.conversational_search_tool
            | .index_config = [{connection_id: $id, app_id: $app,
                                elastic_search: {url: $url, index: $index, field_mapping: $mapping}}]),
          prioritize_built_in_index: false, workspace_id: $workspace}' <<< "$KNOWLEDGE_BASE_SPEC")

    resolve_resource knowledge-bases "$KNOWLEDGE_BASE_NAME" "$KNOWLEDGE_BASE_ID"
    if [[ -n "$RESOLVED_ID" ]]; then
        KNOWLEDGE_BASE_ID=$RESOLVED_ID
        api PATCH "/knowledge-bases/$KNOWLEDGE_BASE_ID/documents" --form-string "knowledge_base=$spec"
        expect "Update knowledge base" 200 201 204
    else
        api POST /knowledge-bases/documents --form-string "knowledge_base=$spec"
        expect "Create knowledge base" 200 201
        KNOWLEDGE_BASE_ID=$(echo "$BODY" | jq -r '.knowledge_base // .id // empty')
        if [[ -z "$KNOWLEDGE_BASE_ID" ]]; then
            fail "Unable to get the knowledge base ID"
        fi
        CREATED_KNOWLEDGE_BASE=true
    fi
    wait_for_knowledge_base
}

# Waits for the knowledge base to be ready. The knowledge base is ready when it reports ready (true), or when the
# status of its index is ready. An error status, an unexpected API response, or a timeout fails the deployment.
# A knowledge base on an external index (Elasticsearch) may report neither ready nor an index status, because there is
# no built-in index to build. In that case the timeout is not an error: only a reported state that is not ready fails.
function wait_for_knowledge_base() {
    local ready="unknown"
    local status=""
    for _ in $(seq 1 60); do
        api GET "/knowledge-bases/$KNOWLEDGE_BASE_ID"
        expect "Get knowledge base" 200
        expect_json "Get knowledge base"
        ready=$(jq -r 'if (.ready | type) == "boolean" then (.ready | tostring) else "unknown" end' <<< "$BODY")
        if [[ "$ready" == "true" ]]; then
            return 0
        fi

        api GET "/knowledge-bases/$KNOWLEDGE_BASE_ID/status"
        if [[ "$HTTP_CODE" == "200" ]]; then
            expect_json "Get knowledge base status"
            status=$(jq -r '(.built_in_index_status // "") | ascii_downcase' <<< "$BODY")
            if [[ "$status" == "ready" ]]; then
                return 0
            elif [[ "$status" == "error" ]]; then
                fail "The knowledge base failed: $(jq -r '.built_in_index_status_msg // empty' <<< "$BODY" | head -c 500)"
            fi
        elif [[ "$HTTP_CODE" == "401" || "$HTTP_CODE" == "403" ]]; then
            expect "Get knowledge base status" 200
        fi
        sleep 2
    done
    if [[ "$ready" == "unknown" && -z "$status" ]]; then
        echo "Warning: the knowledge base does not report its readiness (external index), continuing" >&2
        return 0
    fi
    fail "Timed out waiting for the knowledge base to become ready (ready: $ready, index status: ${status:-not reported})"
}

##############################################################################
# Agent
##############################################################################

function ensure_agent() {
    local llm
    llm=$(jq -r '.llm // empty' <<< "$AGENT_SPEC")
    if [[ -z "$llm" ]]; then
        api GET /models/list
        expect "List models" 200
        llm=$(echo "$BODY" | jq -r '[.resources[] | select(.tags // [] | index("default"))][0].id // empty')
        if [[ -z "$llm" ]]; then
            fail "No default model found in the watsonx Orchestrate instance. Set the agent llm in the agent artifact"
        fi
    fi

    local knowledge_bases="[]"
    if use_knowledge_base; then
        knowledge_bases=$(jq -nc --arg id "$KNOWLEDGE_BASE_ID" '[$id]')
    fi
    local spec
    spec=$(jq -c --arg name "$AGENT_NAME" --arg llm "$llm" --argjson kb "$knowledge_bases" --arg workspace "$WORKSPACE_ID" --arg marker "$OWNER_MARKER" \
        '{additional_properties: {}, spec_version: "v1", kind: "native", name: $name, description: ((.description // "") + " [" + $marker + "]"),
          context_access_enabled: true, context_variables: [], restrictions: "editable", llm: $llm,
          style: "react_intrinsic", hide_reasoning: false, instructions: .instructions,
          collaborators: [], tools: [], toolkits: [], skills: [],
          plugins: {agent_pre_invoke: [], agent_post_invoke: []}, hidden: false,
          knowledge_base: $kb, workspace_id: $workspace}' <<< "$AGENT_SPEC")

    resolve_resource agents "$AGENT_NAME" "$AGENT_ID"
    if [[ -n "$RESOLVED_ID" ]]; then
        AGENT_ID=$RESOLVED_ID
        json_post PATCH "/agents/$AGENT_ID" <<< "$spec"
        expect "Update agent" 200 201 204
    else
        json_post POST /agents <<< "$spec"
        expect "Create agent" 200 201
        AGENT_ID=$(echo "$BODY" | jq -r '.id // empty')
        if [[ -z "$AGENT_ID" ]]; then
            fail "Unable to get the agent ID"
        fi
        CREATED_AGENT=true
    fi
}

function get_live_environment() {
    api GET "/agents/$AGENT_ID/environment"
    expect "Get agent environments" 200
    expect_json "Get agent environments"
    AGENT_ENVIRONMENT_ID=$(echo "$BODY" | jq -r '[.[] | select(.name == "live")][0].id // empty')
    if [[ -z "$AGENT_ENVIRONMENT_ID" ]]; then
        fail "The live environment of the agent was not found"
    fi
}

function deploy_agent() {
    get_live_environment
    json_post POST "/agents/$AGENT_ID/releases" <<< "$(jq -nc --arg env "$AGENT_ENVIRONMENT_ID" '{environment_id: $env}')"
    expect "Deploy agent" 200 201

    local status
    for _ in $(seq 1 150); do
        api GET "/agents/$AGENT_ID/releases/status?environment_id=$AGENT_ENVIRONMENT_ID"
        expect "Get agent deployment status" 200
        status=$(echo "$BODY" | jq -r '.deployment_status')
        if [[ "$status" == "success" ]]; then
            return 0
        elif [[ "$status" == "failed" ]]; then
            fail "Deployment of the agent failed"
        fi
        sleep 2
    done
    fail "Timed out waiting for the agent deployment"
}

##############################################################################
# Removal
##############################################################################

function delete_by_id() {
    # $1 - API path of the resource
    api DELETE "$1"
    expect "Delete $1" 200 202 204 404
}

# Deletes the connection only if it is still the one that was created by this deployment
function delete_connection() {
    if [[ -z "$CONNECTION_ID" || -z "${CONNECTION_APP_ID:-}" ]]; then
        return 0
    fi
    local found_id
    found_id=$(get_connection_id "$CONNECTION_APP_ID")
    if [[ "$found_id" == "$CONNECTION_ID" ]]; then
        delete_by_id "/connections/applications/$CONNECTION_APP_ID"
    elif [[ -n "$found_id" ]]; then
        echo "Warning: the connection '$CONNECTION_APP_ID' is not the one created by this deployment, it is not deleted" >&2
    fi
}

# Removes the knowledge base and the connection when they are no longer used (the Elastic input was removed)
function remove_unused_knowledge_base() {
    if [[ -n "$KNOWLEDGE_BASE_ID" ]]; then
        delete_by_id "/knowledge-bases/$KNOWLEDGE_BASE_ID"
    fi
    delete_connection
    KNOWLEDGE_BASE_ID=""
    CONNECTION_ID=""
    CONNECTION_APP_ID=""
}

# Deletes without failing, used to clean up after an error. An unexpected HTTP response (for example 403 or 500)
# is reported as a failure, the same as in delete_by_id.
function try_delete() {
    if (delete_by_id "$1") > /dev/null 2>&1; then
        echo "Removed $1" >&2
    else
        echo "Warning: unable to remove $1, remove it manually" >&2
    fi
}

# If the run fails, remove the resources created by this run (not the ones that existed before)
function rollback() {
    local status=$?
    trap - EXIT
    set +e
    if [[ "$status" -ne 0 ]]; then
        if [[ -n "$CREATED_AGENT" ]]; then
            try_delete "/agents/$AGENT_ID"
        fi
        if [[ -n "$CREATED_KNOWLEDGE_BASE" ]]; then
            try_delete "/knowledge-bases/$KNOWLEDGE_BASE_ID"
        fi
        if [[ -n "$CREATED_CONNECTION" ]]; then
            try_delete "/connections/applications/$CONNECTION_APP_ID"
        fi
    fi
    exit "$status"
}

##############################################################################
# Lifecycle actions
##############################################################################

# Creates or updates the connection, the knowledge base and the agent, and deploys the agent.
# Usage: apply_configuration create|update
# On update the IDs of the previous run are read from stdin.
function apply_configuration() {
    if [[ "$1" == "update" ]]; then
        read_state
    fi
    get_token
    trap rollback EXIT
    if use_knowledge_base; then
        ensure_connection
        ensure_knowledge_base
    fi
    ensure_agent
    deploy_agent
    if ! use_knowledge_base; then
        # The agent no longer references the knowledge base
        remove_unused_knowledge_base
    fi
    trap - EXIT
    print_output
}

# Prints the current state. The state is compared with the one stored in Terraform:
# - if anything is missing or does not match (including the agent itself), the output has a "drift" field, which
#   makes Terraform run the update command to repair it. The state is kept, because it holds the IDs of the knowledge
#   base and the connection that are still owned by this deployment
# - nothing is printed (the resource is removed from the state) only when the state has no agent ID
function read_configuration() {
    local state
    state=$(cat)
    read_state <<< "$state"
    if [[ -z "$AGENT_ID" ]]; then
        exit 0
    fi
    # The API key in the state may have been revoked after a rotation. Keep the state as it is, so that the
    # next apply can update the resource with the new credentials instead of replacing it.
    if ! get_token soft; then
        echo "Warning: unable to get an IAM token with the API key in the state. The resource is not verified, apply to update the credentials" >&2
        echo "$state" | jq -S 'del(.drift)'
        return 0
    fi

    local drift=""
    if ! resource_exists "/agents/$AGENT_ID" 404; then
        # Keep the state: the update command creates the agent again and uses the knowledge base and the connection
        # that are recorded in it
        drift="$drift;the agent does not exist"
    else
        if use_knowledge_base && ! jq -e --arg id "$KNOWLEDGE_BASE_ID" '(.knowledge_base // []) | index($id) != null' <<< "$BODY" > /dev/null; then
            drift="$drift;the agent does not use the knowledge base"
        fi

        api GET "/agents/$AGENT_ID/environment"
        expect "Get agent environments" 200
        expect_json "Get agent environments"
        local live
        live=$(jq -c '[.[] | select(.name == "live")][0] // {}' <<< "$BODY")
        if [[ -z "$(jq -r '.current_version // empty' <<< "$live")" ]]; then
            drift="$drift;the agent is not deployed to the live environment"
        fi
        local live_environment_id
        live_environment_id=$(jq -r '.id // empty' <<< "$live")
        if [[ -z "$live_environment_id" ]]; then
            drift="$drift;the live environment of the agent was not found"
        else
            AGENT_ENVIRONMENT_ID=$live_environment_id
        fi
    fi

    if use_knowledge_base; then
        local environment found_id
        found_id=$(get_connection_id "$CONNECTION_APP_ID")
        if [[ -z "$CONNECTION_ID" || "$found_id" != "$CONNECTION_ID" ]]; then
            drift="$drift;the connection does not exist"
        else
            for environment in draft live; do
                if ! resource_exists "/connections/applications/$CONNECTION_APP_ID/configurations/$environment" 404; then
                    drift="$drift;the $environment connection configuration does not exist"
                fi
                if ! resource_exists "/connections/applications/runtime_credentials?app_id=$CONNECTION_APP_ID&env=$environment" 400 404; then
                    drift="$drift;the $environment connection credentials do not exist"
                fi
            done
        fi

        if [[ -z "$KNOWLEDGE_BASE_ID" ]] || ! resource_exists "/knowledge-bases/$KNOWLEDGE_BASE_ID" 404; then
            drift="$drift;the knowledge base does not exist"
        else
            expect_json "Get knowledge base"
            if ! jq -e --arg id "$CONNECTION_ID" --arg index "$ELASTIC_INDEX_NAME" \
                '(.ready != false)
                 and ((.conversational_search_tool.index_config[0].connection_id // $id) == $id)
                 and ((.conversational_search_tool.index_config[0].elastic_search.index // $index) == $index)' <<< "$BODY" > /dev/null; then
                drift="$drift;the knowledge base is not ready or does not use the expected connection and index"
            fi
        fi
    fi

    if [[ -n "$drift" ]]; then
        echo "Configuration drift detected: ${drift#;}" >&2
    fi
    print_output "${drift#;}"
}

# Deletes only the resources recorded in the state, which were created by this deployment
function destroy_configuration() {
    read_state
    get_token
    if [[ -n "$AGENT_ID" ]]; then
        delete_by_id "/agents/$AGENT_ID"
    fi
    if [[ -n "$KNOWLEDGE_BASE_ID" ]]; then
        delete_by_id "/knowledge-bases/$KNOWLEDGE_BASE_ID"
    fi
    delete_connection
}
