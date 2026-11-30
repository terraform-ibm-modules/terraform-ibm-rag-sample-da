locals {
  use_knowledge_base = nonsensitive(var.elastic_service_binding != null)
  prefix             = var.prefix != null ? (var.prefix != "" ? replace(var.prefix, "-", "_") : null) : null
  # watsonx Orchestrate resource names can't contain hyphens
  agent_name          = try("${local.prefix}_gen_ai_rag_sample_app_agent", "gen_ai_rag_sample_app_agent")
  knowledge_base_name = try("${local.prefix}_gen_ai_rag_sample_app_faqs", "gen_ai_rag_sample_app_faqs")
  connection_app_id   = try("${local.prefix}_gen_ai_rag_sample_app_elastic", "gen_ai_rag_sample_app_elastic")

  orchestrate_api_url = "https://api.${var.watsonx_orchestrate_region}.watson-orchestrate.cloud.ibm.com/instances/${var.watsonx_orchestrate_instance_guid}/v1/orchestrate"
}

# Note: the watsonx Orchestrate instance is configured using the same REST API that the orchestrate ADK CLI uses.
# The watsonx Assistant v1/v2 APIs used before are not available for watsonx Orchestrate instances.
# The Elastic CA certificate has to be passed to Orchestrate, which restapi provider can not do,
# therefore the APIs are called from shell_script.

resource "random_uuid" "deployment_id" {}

# The IDs stored in the state belong to one watsonx Orchestrate instance. When the instance changes, the update command
# would look them up in the new instance and create new resources there, leaving the original ones unmanaged.
# This resource forces the replacement of the configuration instead: the delete command runs against the previous
# instance (its endpoint and credentials come from the state) before the resources are created in the new instance.
resource "terraform_data" "orchestrate_instance" {
  triggers_replace = local.orchestrate_api_url
}

resource "shell_script" "watson_orchestrate" {
  lifecycle_commands {
    create = <<-EOT
      set -e
      source ./${path.module}/scripts/orchestrate-utils.sh
      apply_configuration create
    EOT
    # The IDs of the resources stored in the state are passed to update, read and delete on stdin
    update = <<-EOT
      set -e
      source ./${path.module}/scripts/orchestrate-utils.sh
      apply_configuration update
    EOT
    read   = <<-EOT
      set -e
      source ./${path.module}/scripts/orchestrate-utils.sh
      read_configuration
    EOT
    delete = <<-EOT
      set -e
      source ./${path.module}/scripts/orchestrate-utils.sh
      destroy_configuration
    EOT
  }

  environment = {
    ORCHESTRATE_API_URL   = local.orchestrate_api_url
    DEPLOYMENT_ID         = random_uuid.deployment_id.result
    AGENT_NAME            = local.agent_name
    AGENT_SPEC            = var.agent_spec
    USE_KNOWLEDGE_BASE    = tostring(local.use_knowledge_base)
    CONNECTION_APP_ID     = local.connection_app_id
    KNOWLEDGE_BASE_NAME   = local.knowledge_base_name
    KNOWLEDGE_BASE_SPEC   = var.knowledge_base_spec
    ELASTIC_URL           = local.use_knowledge_base ? var.elastic_service_binding.url : ""
    ELASTIC_CACERT        = local.use_knowledge_base ? var.elastic_service_binding.ca_data_base64 : ""
    ELASTIC_INDEX_NAME    = var.elastic_index_name != null ? var.elastic_index_name : ""
    ELASTIC_FIELD_MAPPING = var.elastic_field_mapping
  }

  # A change of the API key or of the Elastic credentials (for example after a rotation) runs the update command,
  # which stores the new credentials in the connection. The resources are not replaced.
  sensitive_environment = {
    IBMCLOUD_API_KEY = var.watsonx_admin_api_key
    ELASTIC_USERNAME = local.use_knowledge_base ? var.elastic_service_binding.username : ""
    ELASTIC_PASSWORD = local.use_knowledge_base ? var.elastic_service_binding.password : ""
  }

  # A change of the watsonx Orchestrate instance replaces the resource (see above)
  lifecycle {
    replace_triggered_by = [terraform_data.orchestrate_instance]
  }
}
