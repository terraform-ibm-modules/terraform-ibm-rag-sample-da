#!/usr/bin/env bash

# Helpers to configure a watsonx Orchestrate agent that answers from an Elasticsearch knowledge base.
# They use the watsonx Orchestrate REST API (the same API the orchestrate ADK CLI uses) with an IAM bearer token.
#
# Expected environment:
#   ORCHESTRATE_API_URL  - https://api.<region>.watson-orchestrate.cloud.ibm.com/instances/<guid>/v1/orchestrate
#   IBMCLOUD_API_KEY     - API key used to get the IAM token
#   CONNECTION_APP_ID    - app ID of the connection that holds the Elasticsearch credentials
#   KNOWLEDGE_BASE_NAME  - name of the knowledge base
#   AGENT_NAME           - name of the agent
#   KNOWLEDGE_BASE_SPEC  - JSON with the knowledge base description and conversational search settings
#   AGENT_SPEC           - JSON with the agent description, instructions and optional llm
#   ELASTIC_URL, ELASTIC_USERNAME, ELASTIC_PASSWORD, ELASTIC_INDEX_NAME, ELASTIC_CACERT (base64)
#   ELASTIC_FIELD_MAPPING - JSON that maps the index fields to the title, body and url of the search results

WORKSPACE_ID="00000000-0000-0000-0000-000000000001" # default workspace of the instance

TOKEN=""
HTTP_CODE=""
BODY=""

function fail() {
    echo "$1" >&2
    exit 1
}

function get_token() {
    TOKEN=$(curl -fLsS -X POST 'https://iam.cloud.ibm.com/identity/token' \
        --max-time 60 \
        -H 'Content-Type: application/x-www-form-urlencoded' \
        -d "grant_type=urn:ibm:params:oauth:grant-type:apikey&apikey=$IBMCLOUD_API_KEY" | jq -r '.access_token')
    if [[ -z "$TOKEN" || "$TOKEN" == "null" ]]; then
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

function json_post() {
    api "$1" "$2" --header 'Content-Type: application/json' --data @-
}

##############################################################################
# Connection with the Elasticsearch credentials
##############################################################################

function ensure_connection() {
    json_post POST /connections/applications <<< "$(jq -nc --arg app "$CONNECTION_APP_ID" '{app_id: $app}')"
    expect "Create connection" 200 201 409

    local config
    config=$(jq -nc --arg app "$CONNECTION_APP_ID" --arg url "$ELASTIC_URL" \
        '{app_id: $app, environment: "draft", preference: "team", security_scheme: "basic_auth", sso: false, server_url: $url}')
    api GET "/connections/applications/$CONNECTION_APP_ID/configurations/draft"
    if [[ "$HTTP_CODE" == "200" ]]; then
        json_post PATCH "/connections/applications/$CONNECTION_APP_ID/configurations/draft" <<< "$config"
        expect "Update connection configuration" 200 201 204
    else
        json_post POST "/connections/applications/$CONNECTION_APP_ID/configurations" <<< "$config"
        expect "Create connection configuration" 200 201
    fi

    # The credentials are passed to curl on stdin to keep them out of the process list
    local credentials_request
    credentials_request=$(jq -nc --arg username "$ELASTIC_USERNAME" --arg password "$ELASTIC_PASSWORD" --arg cert "$(base64 -d <<< "$ELASTIC_CACERT")" \
        '{runtime_credentials: {username: $username, password: $password, server_cert: $cert}}')
    api GET "/connections/applications/runtime_credentials?app_id=$CONNECTION_APP_ID&env=draft"
    if [[ "$HTTP_CODE" == "200" ]]; then
        json_post PATCH "/connections/applications/$CONNECTION_APP_ID/configs/draft/runtime_credentials" <<< "$credentials_request"
        expect "Update connection credentials" 200 201 204
    else
        json_post POST "/connections/applications/$CONNECTION_APP_ID/configs/draft/runtime_credentials" <<< "$credentials_request"
        expect "Create connection credentials" 200 201
    fi

    api GET "/connections/applications?app_id=$CONNECTION_APP_ID"
    expect "Get connection" 200
    CONNECTION_ID=$(echo "$BODY" | jq -r '.connection_id')
}

##############################################################################
# Knowledge base
##############################################################################

function find_id_by_name() {
    # $1 - API collection (agents, knowledge-bases), $2 - name
    api GET "/$1?names=$2&include_hidden=true&workspace_id=$WORKSPACE_ID&include=global"
    expect "Get $1" 200
    echo "$BODY" | jq -r --arg name "$2" 'if type == "array" then . else [] end | map(select(.name == $name)) | .[0].id // empty'
}

function ensure_knowledge_base() {
    # Verify Orchestrate can reach Elasticsearch with the credentials before creating the knowledge base
    json_post POST /knowledge-bases/validate-creds <<< "$(jq -nc --arg id "$CONNECTION_ID" --arg url "$ELASTIC_URL" \
        '{connection_id: $id, connection_type: "elastic_search", vector_index_type: "elastic_search", url: $url}')"
    expect "Validate Elasticsearch connection" 200

    local spec
    spec=$(jq -c --arg name "$KNOWLEDGE_BASE_NAME" --arg app "$CONNECTION_APP_ID" --arg id "$CONNECTION_ID" \
        --arg url "$ELASTIC_URL" --arg index "$ELASTIC_INDEX_NAME" --arg workspace "$WORKSPACE_ID" \
        --argjson mapping "$ELASTIC_FIELD_MAPPING" \
        '{spec_version: "v1", kind: "knowledge_base", name: $name, description: .description,
          conversational_search_tool: (.conversational_search_tool
            | .index_config = [{connection_id: $id, app_id: $app,
                                elastic_search: {url: $url, index: $index, field_mapping: $mapping}}]),
          prioritize_built_in_index: false, workspace_id: $workspace}' <<< "$KNOWLEDGE_BASE_SPEC")

    KNOWLEDGE_BASE_ID=$(find_id_by_name knowledge-bases "$KNOWLEDGE_BASE_NAME")
    if [[ -n "$KNOWLEDGE_BASE_ID" ]]; then
        api PATCH "/knowledge-bases/$KNOWLEDGE_BASE_ID/documents" --form-string "knowledge_base=$spec"
        expect "Update knowledge base" 200 201 204
    else
        api POST /knowledge-bases/documents --form-string "knowledge_base=$spec"
        expect "Create knowledge base" 200 201
        KNOWLEDGE_BASE_ID=$(echo "$BODY" | jq -r '.knowledge_base // .id')
    fi
    if [[ -z "$KNOWLEDGE_BASE_ID" || "$KNOWLEDGE_BASE_ID" == "null" ]]; then
        fail "Unable to get the knowledge base ID"
    fi
    wait_for_knowledge_base
}

# Waits for the knowledge base index to be ready. The status is not reported for every knowledge base,
# so a timeout is not an error: only an explicit error status fails.
function wait_for_knowledge_base() {
    local status=""
    for _ in $(seq 1 30); do
        api GET "/knowledge-bases/$KNOWLEDGE_BASE_ID/status"
        if [[ "$HTTP_CODE" == "200" ]]; then
            status=$(echo "$BODY" | jq -r '.built_in_index_status // empty | ascii_downcase')
            if [[ "$status" == "ready" ]]; then
                return 0
            elif [[ "$status" == "error" ]]; then
                fail "The knowledge base failed: $(echo "$BODY" | jq -r '.built_in_index_status_msg // empty' | head -c 500)"
            elif [[ -z "$status" ]]; then
                return 0
            fi
        fi
        sleep 2
    done
    echo "Warning: the knowledge base is not ready yet (status: ${status:-unknown}), continuing" >&2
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

    local spec
    spec=$(jq -c --arg name "$AGENT_NAME" --arg llm "$llm" --arg kb "$KNOWLEDGE_BASE_ID" --arg workspace "$WORKSPACE_ID" \
        '{additional_properties: {}, spec_version: "v1", kind: "native", name: $name, description: .description,
          context_access_enabled: true, context_variables: [], restrictions: "editable", llm: $llm,
          style: "react_intrinsic", hide_reasoning: false, instructions: .instructions,
          collaborators: [], tools: [], toolkits: [], skills: [],
          plugins: {agent_pre_invoke: [], agent_post_invoke: []}, hidden: false,
          knowledge_base: [$kb], workspace_id: $workspace}' <<< "$AGENT_SPEC")

    AGENT_ID=$(find_id_by_name agents "$AGENT_NAME")
    if [[ -n "$AGENT_ID" ]]; then
        json_post PATCH "/agents/$AGENT_ID" <<< "$spec"
        expect "Update agent" 200 201 204
    else
        json_post POST /agents <<< "$spec"
        expect "Create agent" 200 201
        AGENT_ID=$(echo "$BODY" | jq -r '.id')
    fi
    if [[ -z "$AGENT_ID" || "$AGENT_ID" == "null" ]]; then
        fail "Unable to get the agent ID"
    fi
}

function get_live_environment_id() {
    api GET "/agents/$AGENT_ID/environment"
    expect "Get agent environments" 200
    AGENT_ENVIRONMENT_ID=$(echo "$BODY" | jq -r '[.[] | select(.name == "live")][0].id // empty')
    if [[ -z "$AGENT_ENVIRONMENT_ID" ]]; then
        fail "The live environment of the agent was not found"
    fi
}

function deploy_agent() {
    get_live_environment_id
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
# Lifecycle actions
##############################################################################

function print_output() {
    jq -nS --arg agent_id "$AGENT_ID" --arg agent_environment_id "$AGENT_ENVIRONMENT_ID" --arg knowledge_base_id "$KNOWLEDGE_BASE_ID" \
        '{"agent_id": $agent_id, "agent_environment_id": $agent_environment_id, "knowledge_base_id": $knowledge_base_id}'
}

# Creates or updates the connection, the knowledge base and the agent, and deploys the agent
function apply_configuration() {
    get_token
    ensure_connection
    ensure_knowledge_base
    ensure_agent
    deploy_agent
    print_output
}

# Prints the current state, fails when the agent no longer exists
function read_configuration() {
    get_token
    AGENT_ID=$(find_id_by_name agents "$AGENT_NAME")
    if [[ -z "$AGENT_ID" ]]; then
        exit 1
    fi
    KNOWLEDGE_BASE_ID=$(find_id_by_name knowledge-bases "$KNOWLEDGE_BASE_NAME")
    get_live_environment_id
    print_output
}

function delete_by_id() {
    # $1 - API path of the resource
    api DELETE "$1"
    expect "Delete $1" 200 202 204 404
}

# Deletes only the resources created by this module
function destroy_configuration() {
    get_token
    local id
    id=$(find_id_by_name agents "$AGENT_NAME")
    if [[ -n "$id" ]]; then
        delete_by_id "/agents/$id"
    fi
    id=$(find_id_by_name knowledge-bases "$KNOWLEDGE_BASE_NAME")
    if [[ -n "$id" ]]; then
        delete_by_id "/knowledge-bases/$id"
    fi
    delete_by_id "/connections/applications/$CONNECTION_APP_ID"
}
