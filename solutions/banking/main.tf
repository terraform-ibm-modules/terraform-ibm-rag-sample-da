##############################################################################
# CRN Parsers
##############################################################################

module "watsonx_orchestrate_crn_parser" {
  source  = "terraform-ibm-modules/common-utilities/ibm//modules/crn-parser"
  version = "1.9.0"
  crn     = var.watsonx_orchestrate_instance_crn
}

module "watson_discovery_crn_parser" {
  count   = var.watson_discovery_instance_crn != null ? 1 : 0
  source  = "terraform-ibm-modules/common-utilities/ibm//modules/crn-parser"
  version = "1.9.0"
  crn     = var.watson_discovery_instance_crn
}

module "watsonx_machine_learning_crn_parser" {
  count   = var.watsonx_machine_learning_instance_crn != null ? 1 : 0
  source  = "terraform-ibm-modules/common-utilities/ibm//modules/crn-parser"
  version = "1.9.0"
  crn     = var.watsonx_machine_learning_instance_crn
}

module "secrets_manager_crn_parser" {
  source  = "terraform-ibm-modules/common-utilities/ibm//modules/crn-parser"
  version = "1.9.0"
  crn     = var.secrets_manager_instance_crn
}

##############################################################################
# Data Sources for Resource Lookups
##############################################################################

data "ibm_resource_instance" "watsonx_ml_instance" {
  count      = var.watsonx_machine_learning_instance_crn != null ? 1 : 0
  identifier = module.watsonx_machine_learning_crn_parser[0].service_instance
}

locals {
  # Parsed CRN values
  watsonx_orchestrate_instance_guid       = module.watsonx_orchestrate_crn_parser.service_instance
  watsonx_orchestrate_instance_region     = module.watsonx_orchestrate_crn_parser.region
  watsonx_orchestrate_instance_account_id = module.watsonx_orchestrate_crn_parser.account_id
  watson_discovery_instance_guid          = var.watson_discovery_instance_crn != null ? module.watson_discovery_crn_parser[0].service_instance : null
  watson_discovery_region                 = var.watson_discovery_instance_crn != null ? module.watson_discovery_crn_parser[0].region : null


  watsonx_machine_learning_instance_resource_name = var.watsonx_machine_learning_instance_crn != null ? data.ibm_resource_instance.watsonx_ml_instance[0].name : null
  watsonx_machine_learning_region                 = var.watsonx_machine_learning_instance_crn != null ? module.watsonx_machine_learning_crn_parser[0].region : null

  secrets_manager_guid   = module.secrets_manager_crn_parser.service_instance
  secrets_manager_region = module.secrets_manager_crn_parser.region

  use_watson_discovery         = var.watson_discovery_instance_crn != null
  use_watsonx_machine_learning = (var.watsonx_machine_learning_instance_crn != null && var.watson_project_name != null) ? true : false
  use_elastic_index            = (var.elastic_instance_crn != null) ? true : false

  cos_instance_name                = try("${local.prefix}-rag-sample-app-cos", "gen-ai-rag-sample-app-cos")
  cos_kms_new_key_name             = try("${local.prefix}-${var.cos_kms_new_key_name}", var.cos_kms_new_key_name)
  watson_discovery_url             = local.use_watson_discovery ? "//api.${local.watson_discovery_region}.discovery.watson.cloud.ibm.com/instances/${local.watson_discovery_instance_guid}" : null
  watson_discovery_project_name    = try("${local.prefix}-gen-ai-rag-sample-app-project", "gen-ai-rag-sample-app-project")
  watson_discovery_collection_name = try("${local.prefix}-gen-ai-rag-sample-app-data", "gen-ai-rag-sample-app-data")
  watsonx_ml_project_name          = try("${local.prefix}-${var.watson_project_name}", var.watson_project_name)

  # Construct region-aware watsonx project URL
  # au-syd and ca-tor use dai.cloud.ibm.com, others use dataplatform.cloud.ibm.com
  watsonx_project_base_url = local.use_watsonx_machine_learning ? (
    contains(["au-syd", "ca-tor"], local.watsonx_machine_learning_region) ?
    "https://${local.watsonx_machine_learning_region}.dai.cloud.ibm.com" :
    "https://${local.watsonx_machine_learning_region}.dataplatform.cloud.ibm.com"
  ) : null

  sensitive_tokendata = sensitive(data.ibm_iam_auth_token.tokendata.iam_access_token)

  sm_secret_group_name = "default"
  secret_group_id      = [for sg in data.ibm_sm_secret_groups.secret_groups.secret_groups : sg.id if sg.name == local.sm_secret_group_name][0]
  generate_signing_key = var.create_secrets && (var.signing_key == null || var.signing_key == "")

  # Translate index name to lowercase to avoid Elastic errors
  elastic_index_name       = lower(try("${local.prefix}-${var.elastic_index_name}", var.elastic_index_name))
  elastic_credentials_data = local.use_elastic_index ? jsondecode(data.ibm_resource_key.elastic_credentials[0].credentials_json).connection.https : null
  # Compose the URL without credentials to keep the latter sensitive
  elastic_service_binding = local.use_elastic_index ? {
    url            = "${local.elastic_credentials_data.scheme}://${local.elastic_credentials_data.hosts[0].hostname}:${local.elastic_credentials_data.hosts[0].port}"
    username       = local.elastic_credentials_data.authentication.username
    password       = local.elastic_credentials_data.authentication.password
    ca_data_base64 = local.elastic_credentials_data.certificate.certificate_base64
  } : null

  cd_instance = var.create_continuous_delivery_service_instance ? ibm_resource_instance.cd_instance : null

  prefix = var.prefix != null ? (var.prefix != "" ? var.prefix : null) : null
}

data "ibm_sm_secret_groups" "secret_groups" {
  instance_id   = local.secrets_manager_guid
  region        = local.secrets_manager_region
  endpoint_type = var.secrets_manager_endpoint_type
}

data "ibm_iam_auth_token" "tokendata" {}

# Resource group - create if it doesn't exist
module "resource_group" {
  providers = {
    ibm = ibm.ibm_resources
  }
  source                       = "terraform-ibm-modules/resource-group/ibm"
  version                      = "1.6.1"
  resource_group_name          = var.use_existing_resource_group == false ? var.resource_group_name : null
  existing_resource_group_name = var.use_existing_resource_group == true ? var.resource_group_name : null
}

# secrets manager secrets - IBM IAM API KEY
module "secrets_manager_secret_ibm_iam" {
  providers = {
    ibm = ibm.sm_resources
  }
  count                   = var.create_secrets ? 1 : 0
  source                  = "terraform-ibm-modules/secrets-manager-secret/ibm"
  version                 = "1.10.1"
  region                  = local.secrets_manager_region
  secrets_manager_guid    = local.secrets_manager_guid
  secret_name             = try("${local.prefix}-ibmcloud-api-key", "ibmcloud-api-key")
  secret_description      = "IBM IAM Api key"
  secret_type             = "arbitrary" #checkov:skip=CKV_SECRET_6
  secret_group_id         = local.secret_group_id
  secret_payload_password = var.ibmcloud_api_key
  endpoint_type           = var.secrets_manager_endpoint_type
}

data "ibm_resource_instance" "secrets_manager_name" {
  count      = local.generate_signing_key ? 1 : 0
  identifier = local.secrets_manager_guid
}


# generate signing key if it is not provided.
module "gpg_signing_key" {
  count                = local.generate_signing_key ? 1 : 0
  source               = "git::https://github.com/terraform-ibm-modules/terraform-ibm-devsecops-alm.git//prereqs?ref=v3.1.5"
  ibmcloud_api_key     = var.ibmcloud_api_key
  gpg_name             = var.gpg_name
  gpg_email            = var.gpg_email
  sm_resource_group    = var.secrets_manager_resource_group_name
  sm_location          = local.secrets_manager_region
  sm_instance_id       = local.secrets_manager_guid
  sm_name              = data.ibm_resource_instance.secrets_manager_name[0].name
  sm_endpoint_type     = var.secrets_manager_endpoint_type
  sm_exists            = true
  create_secret_group  = false
  create_signing_key   = true
  sm_secret_group_name = local.sm_secret_group_name
}

# secrets manager secrets - IBM signing key
module "secrets_manager_secret_signing_key" {
  providers = {
    ibm = ibm.sm_resources
  }
  count                   = var.create_secrets ? 1 : 0
  source                  = "terraform-ibm-modules/secrets-manager-secret/ibm"
  version                 = "1.10.1"
  region                  = local.secrets_manager_region
  secrets_manager_guid    = local.secrets_manager_guid
  secret_group_id         = local.secret_group_id
  secret_name             = try("${local.prefix}-signing-key", "signing-key")
  secret_description      = "IBM Signing GPG key"
  secret_type             = "arbitrary" #checkov:skip=CKV_SECRET_6
  secret_payload_password = var.signing_key == null ? module.gpg_signing_key[0].gpg_key : var.signing_key
  endpoint_type           = var.secrets_manager_endpoint_type
}

# secrets manager secrets - WATSONX ADMIN API KEY
module "secrets_manager_secret_watsonx_admin_api_key" {
  providers = {
    ibm = ibm.sm_resources
  }
  count                   = (var.create_secrets && var.watsonx_admin_api_key != null) ? 1 : 0
  source                  = "terraform-ibm-modules/secrets-manager-secret/ibm"
  version                 = "1.10.1"
  region                  = local.secrets_manager_region
  secrets_manager_guid    = local.secrets_manager_guid
  secret_group_id         = local.secret_group_id
  secret_name             = try("${local.prefix}-watsonx-admin-api-key", "watsonx-admin-api-key")
  secret_description      = "watsonx Admin API Key"
  secret_type             = "arbitrary" #checkov:skip=CKV_SECRET_6
  secret_payload_password = var.watsonx_admin_api_key
  endpoint_type           = var.secrets_manager_endpoint_type
}


data "ibm_resource_group" "toolchain_resource_group_id" {
  provider = ibm.ibm_resources
  name     = var.toolchain_resource_group
}

# create CD service for toolchain use if variable is set
resource "ibm_resource_instance" "cd_instance" {
  provider          = ibm.ibm_resources
  count             = var.create_continuous_delivery_service_instance ? 1 : 0
  name              = try("${local.prefix}-cd-instance", "cd-instance")
  service           = "continuous-delivery"
  plan              = "professional"
  location          = var.toolchain_region
  resource_group_id = data.ibm_resource_group.toolchain_resource_group_id.id
}

# ----------------------- Cluster deployment options
module "cluster_ingress" {
  providers = {
    restapi = restapi.oc_api
    ibm     = ibm.ibm_resources
  }
  count              = var.cluster_name != null && var.provision_public_ingress ? 1 : 0
  source             = "../../modules/roks-ingress"
  prefix             = var.prefix
  cluster_name       = var.cluster_name
  cluster_zone_count = var.cluster_zone_count
}


# ----------------------- watsonx services configuration
module "configure_wml_project" {
  providers = {
    ibm                           = ibm.ibm_resources
    ibm.ibm_resources             = ibm.ibm_resources
    restapi.restapi_watsonx_admin = restapi.restapi_watsonx_admin
  }
  count                     = local.use_watsonx_machine_learning ? 1 : 0
  source                    = "../../modules/watson-machine-learning"
  watsonx_project_delegated = var.cos_kms_crn != null ? true : false

  # watsonx Machine Learning Instance (parsed from CRN)
  watson_ml_instance_crn           = var.watsonx_machine_learning_instance_crn
  watson_ml_instance_resource_name = local.watsonx_machine_learning_instance_resource_name

  # watsonx Project Configuration
  watson_ml_project_name      = local.watsonx_ml_project_name
  watson_ml_project_sensitive = var.watson_project_sensitive

  # Resource Group and Object Storage
  resource_group_id    = module.resource_group.resource_group_id
  cos_instance_name    = local.cos_instance_name
  cos_kms_crn          = var.cos_kms_crn
  cos_kms_key_crn      = var.cos_kms_key_crn
  cos_kms_ring_id      = var.cos_kms_ring_id
  cos_kms_new_key_name = local.cos_kms_new_key_name
}

moved {
  from = module.configure_project
  to   = module.configure_wml_project[0].module.configure_project
}

moved {
  from = module.cos.module.cos_instance[0].ibm_resource_instance.cos_instance[0]
  to   = module.configure_wml_project[0].module.cos.module.cos_instance[0].ibm_resource_instance.cos_instance[0]
}

# Discovery project creation
module "configure_discovery_project" {
  count                                      = local.use_watson_discovery ? 1 : 0
  source                                     = "../../modules/watson-discovery"
  watson_discovery_url                       = local.watson_discovery_url
  watson_discovery_project_name              = local.watson_discovery_project_name
  watson_discovery_collection_name           = local.watson_discovery_collection_name
  watson_discovery_collection_artifacts_path = "${path.module}/artifacts/WatsonDiscovery"
  sensitive_tokendata                        = local.sensitive_tokendata
  depends_on                                 = [data.ibm_iam_auth_token.tokendata]
}

moved {
  from = restapi_object.configure_discovery_project
  to   = module.configure_discovery_project[0].restapi_object.configure_discovery_project
}
moved {
  from = restapi_object.configure_discovery_collection
  to   = module.configure_discovery_project[0].restapi_object.configure_discovery_collection
}

moved {
  from = null_resource.discovery_file_upload
  to   = module.configure_discovery_project[0].null_resource.discovery_file_upload
}

# Elastic index creation
data "ibm_resource_key" "elastic_credentials" {
  count                = local.use_elastic_index ? 1 : 0
  resource_instance_id = var.elastic_instance_crn
  name                 = var.elastic_credentials_name
}

# Additional wait for Elasticsearch to be fully ready before attempting connection
# This provides extra buffer time on top of the wait in test resources
resource "time_sleep" "wait_for_elasticsearch" {
  count           = local.use_elastic_index ? 1 : 0
  depends_on      = [data.ibm_resource_key.elastic_credentials]
  create_duration = "180s"
}

module "configure_elastic_index" {
  count                      = local.use_elastic_index ? 1 : 0
  source                     = "../../modules/elastic-index"
  elastic_service_binding    = local.elastic_service_binding
  elastic_index_name         = local.elastic_index_name
  elastic_index_mapping      = jsonencode(jsondecode(file("${path.module}/artifacts/Elasticsearch/elastic-index-schema.json")).schema_mapping)
  elastic_index_entries_file = var.elastic_upload_sample_data ? "${path.module}/artifacts/Elasticsearch/bank-loan-faqs.json" : null
  depends_on                 = [data.ibm_iam_auth_token.tokendata, time_sleep.wait_for_elasticsearch]
}

# The watsonx Assistant module has been replaced by watsonx Orchestrate in this DA.
# The removed block drops the previously provisioned Assistant resources from the state without
# destroying them, so upgrading does not call the Assistant APIs (the Assistant instance may no longer exist).
removed {
  from = module.configure_watson_assistant
  lifecycle {
    destroy = false
  }
}

# protects Assistant resources belonging to older DA versions that used the root-level shell_script resource.
removed {
  from = shell_script.watson_assistant

  lifecycle {
    destroy = false
  }
}

# watsonx Orchestrate agent. The connection and the knowledge base on the Elastic index are created only when the Elastic instance is provided
module "configure_watson_orchestrate" {
  source                            = "../../modules/watson-orchestrate"
  watsonx_admin_api_key             = coalesce(var.watsonx_admin_api_key, var.ibmcloud_api_key)
  prefix                            = var.prefix
  watsonx_orchestrate_instance_guid = local.watsonx_orchestrate_instance_guid
  watsonx_orchestrate_region        = local.watsonx_orchestrate_instance_region
  watsonx_orchestrate_account_id    = local.watsonx_orchestrate_instance_account_id
  agent_spec                        = file("${path.module}/artifacts/watsonx.Orchestrate/${local.use_elastic_index ? "banking-agent.json" : "banking-agent-no-knowledge-base.json"}")
  knowledge_base_spec               = file("${path.module}/artifacts/watsonx.Orchestrate/banking-knowledge-base.json")
  elastic_service_binding           = local.elastic_service_binding
  elastic_index_name                = local.use_elastic_index ? local.elastic_index_name : null
  elastic_field_mapping             = jsonencode(jsondecode(file("${path.module}/artifacts/Elasticsearch/elastic-index-schema.json")).schema_mapping)
  depends_on                        = [data.ibm_iam_auth_token.tokendata, module.configure_elastic_index]
}

### Make all pipeline properties dependent on CD instance
### to avoid errors when the toolchains are out of grace period

# Update CI pipeline with Orchestrate instance CRN
resource "ibm_cd_tekton_pipeline_property" "watsonx_orchestrate_instance_crn_pipeline_property_ci" {
  depends_on  = [local.cd_instance]
  provider    = ibm.ibm_resources
  name        = "watsonx_orchestrate_instance_crn"
  pipeline_id = var.ci_pipeline_id
  type        = "text"
  value       = var.watsonx_orchestrate_instance_crn
}

# Update CD pipeline with Orchestrate instance CRN
resource "ibm_cd_tekton_pipeline_property" "watsonx_orchestrate_instance_crn_pipeline_property_cd" {
  depends_on  = [local.cd_instance]
  provider    = ibm.ibm_resources
  name        = "watsonx_orchestrate_instance_crn"
  pipeline_id = var.cd_pipeline_id
  type        = "text"
  value       = var.watsonx_orchestrate_instance_crn
}

# Update CI pipeline with Orchestrate instance region
resource "ibm_cd_tekton_pipeline_property" "watsonx_orchestrate_region_pipeline_property_ci" {
  depends_on  = [local.cd_instance]
  provider    = ibm.ibm_resources
  name        = "watsonx_orchestrate_region"
  pipeline_id = var.ci_pipeline_id
  type        = "text"
  value       = local.watsonx_orchestrate_instance_region
}

# Update CD pipeline with Orchestrate instance region
resource "ibm_cd_tekton_pipeline_property" "watsonx_orchestrate_region_pipeline_property_cd" {
  depends_on  = [local.cd_instance]
  provider    = ibm.ibm_resources
  name        = "watsonx_orchestrate_region"
  pipeline_id = var.cd_pipeline_id
  type        = "text"
  value       = local.watsonx_orchestrate_instance_region
}

# Update CI pipeline with Resource Group
resource "ibm_cd_tekton_pipeline_property" "resource_group_name_pipeline_property_ci" {
  depends_on  = [local.cd_instance]
  count       = var.resource_group_name != null ? 1 : 0
  provider    = ibm.ibm_resources
  name        = "dev-resource-group"
  pipeline_id = var.ci_pipeline_id
  type        = "text"
  value       = var.resource_group_name
}
moved {
  from = ibm_cd_tekton_pipeline_property.resource_group_name_pipeline_property_cd
  to   = ibm_cd_tekton_pipeline_property.resource_group_name_pipeline_property_ci
}

# Update CI pipeline with app flavor
resource "ibm_cd_tekton_pipeline_property" "application_flavor_pipeline_property_ci" {
  depends_on  = [local.cd_instance]
  provider    = ibm.ibm_resources
  name        = "app-flavor"
  pipeline_id = var.ci_pipeline_id
  type        = "text"
  value       = "banking"
}

# Update CD pipeline with app flavor
resource "ibm_cd_tekton_pipeline_property" "application_flavor_pipeline_property_cd" {
  depends_on  = [local.cd_instance]
  provider    = ibm.ibm_resources
  name        = "app-flavor"
  pipeline_id = var.cd_pipeline_id
  type        = "text"
  value       = "banking"
}

# Update CI pipeline with Orchestrate agent ID
resource "ibm_cd_tekton_pipeline_property" "watsonx_orchestrate_agent_id_pipeline_property_ci" {
  provider    = ibm.ibm_resources
  depends_on  = [local.cd_instance]
  name        = "watsonx_orchestrate_agent_id"
  pipeline_id = var.ci_pipeline_id
  type        = "text"
  value       = module.configure_watson_orchestrate.watsonx_orchestrate_agent_id
}

# Update CD pipeline with Orchestrate agent ID
resource "ibm_cd_tekton_pipeline_property" "watsonx_orchestrate_agent_id_pipeline_property_cd" {
  provider    = ibm.ibm_resources
  depends_on  = [local.cd_instance]
  name        = "watsonx_orchestrate_agent_id"
  pipeline_id = var.cd_pipeline_id
  type        = "text"
  value       = module.configure_watson_orchestrate.watsonx_orchestrate_agent_id
}

# Update CI pipeline with Orchestrate agent environment ID
resource "ibm_cd_tekton_pipeline_property" "watsonx_orchestrate_agent_environment_id_pipeline_property_ci" {
  provider    = ibm.ibm_resources
  depends_on  = [local.cd_instance]
  name        = "watsonx_orchestrate_agent_environment_id"
  pipeline_id = var.ci_pipeline_id
  type        = "text"
  value       = module.configure_watson_orchestrate.watsonx_orchestrate_agent_environment_id
}

# Update CD pipeline with Orchestrate agent environment ID
resource "ibm_cd_tekton_pipeline_property" "watsonx_orchestrate_agent_environment_id_pipeline_property_cd" {
  provider    = ibm.ibm_resources
  depends_on  = [local.cd_instance]
  name        = "watsonx_orchestrate_agent_environment_id"
  pipeline_id = var.cd_pipeline_id
  type        = "text"
  value       = module.configure_watson_orchestrate.watsonx_orchestrate_agent_environment_id
}

# Update CI pipeline with Orchestrate orchestration ID
resource "ibm_cd_tekton_pipeline_property" "watsonx_orchestrate_orchestration_id_pipeline_property_ci" {
  provider    = ibm.ibm_resources
  depends_on  = [local.cd_instance]
  name        = "watsonx_orchestrate_orchestration_id"
  pipeline_id = var.ci_pipeline_id
  type        = "text"
  value       = module.configure_watson_orchestrate.watsonx_orchestrate_orchestration_id
}

# Update CI pipeline with Orchestrate host URL
resource "ibm_cd_tekton_pipeline_property" "watsonx_orchestrate_host_url_pipeline_property_ci" {
  provider    = ibm.ibm_resources
  depends_on  = [local.cd_instance]
  name        = "watsonx_orchestrate_host_url"
  pipeline_id = var.ci_pipeline_id
  type        = "text"
  value       = module.configure_watson_orchestrate.watsonx_orchestrate_host_url
}

# Update CD pipeline with Orchestrate orchestration ID
resource "ibm_cd_tekton_pipeline_property" "watsonx_orchestrate_orchestration_id_pipeline_property_cd" {
  provider    = ibm.ibm_resources
  depends_on  = [local.cd_instance]
  name        = "watsonx_orchestrate_orchestration_id"
  pipeline_id = var.cd_pipeline_id
  type        = "text"
  value       = module.configure_watson_orchestrate.watsonx_orchestrate_orchestration_id
}

# Update CD pipeline with Orchestrate host URL
resource "ibm_cd_tekton_pipeline_property" "watsonx_orchestrate_host_url_pipeline_property_cd" {
  provider    = ibm.ibm_resources
  depends_on  = [local.cd_instance]
  name        = "watsonx_orchestrate_host_url"
  pipeline_id = var.cd_pipeline_id
  type        = "text"
  value       = module.configure_watson_orchestrate.watsonx_orchestrate_host_url
}

# Update CI pipeline with public ingress subdomain
resource "ibm_cd_tekton_pipeline_property" "cluster_public_ingress_subdomain_pipeline_property_ci" {
  count       = var.cluster_name != null && var.provision_public_ingress ? 1 : 0
  provider    = ibm.ibm_resources
  depends_on  = [local.cd_instance]
  name        = "cluster_public_ingress_subdomain"
  pipeline_id = var.ci_pipeline_id
  type        = "text"
  value       = module.cluster_ingress[0].cluster_workload_ingress_subdomain
}

# Update CD pipeline with public ingress subdomain
resource "ibm_cd_tekton_pipeline_property" "cluster_public_ingress_subdomain_pipeline_property_cd" {
  count       = var.cluster_name != null && var.provision_public_ingress ? 1 : 0
  provider    = ibm.ibm_resources
  depends_on  = [local.cd_instance]
  name        = "cluster_public_ingress_subdomain"
  pipeline_id = var.cd_pipeline_id
  type        = "text"
  value       = module.cluster_ingress[0].cluster_workload_ingress_subdomain
}

# Random string for webhook token
resource "random_string" "webhook_secret" {
  length  = 48
  special = false
  upper   = false
}

# Create webhook for CI pipeline
resource "ibm_cd_tekton_pipeline_trigger" "ci_pipeline_webhook" {
  provider       = ibm.ibm_resources
  depends_on     = [random_string.webhook_secret, local.cd_instance]
  type           = "generic"
  pipeline_id    = var.ci_pipeline_id
  name           = "rag-webhook-trigger"
  event_listener = "ci-listener-gitlab"
  secret {
    type     = "token_matches"
    source   = "payload"
    key_name = "webhook-token"
    value    = random_string.webhook_secret.result
  }
}

# Ensure webhook trigger runs against correct git branch
resource "ibm_cd_tekton_pipeline_trigger_property" "ci_pipeline_webhook_branch_property" {
  provider    = ibm.ibm_resources
  depends_on  = [ibm_cd_tekton_pipeline_trigger.ci_pipeline_webhook, local.cd_instance]
  name        = "branch"
  pipeline_id = var.ci_pipeline_id
  trigger_id  = ibm_cd_tekton_pipeline_trigger.ci_pipeline_webhook.trigger_id
  type        = "text"
  value       = "main"
}

# Create git trigger for CD pipeline - to run inventory promotion once CI pipeline is complete
resource "ibm_cd_tekton_pipeline_trigger" "cd_pipeline_inventory_promotion_trigger" {
  provider       = ibm.ibm_resources
  depends_on     = [local.cd_instance]
  count          = var.inventory_repo_url != null ? 1 : 0
  type           = "scm"
  pipeline_id    = var.cd_pipeline_id
  name           = "git-inventory-promotion-trigger"
  event_listener = "promotion-listener"
  events         = ["push"]
  source {
    type = "git"
    properties {
      url    = var.inventory_repo_url
      branch = "master"
    }
  }
}

# Trigger webhook to start CI pipeline run
resource "null_resource" "ci_pipeline_run" {
  count = var.trigger_ci_pipeline_run ? 1 : 0
  depends_on = [
    ibm_cd_tekton_pipeline_trigger.ci_pipeline_webhook,
    ibm_cd_tekton_pipeline_trigger_property.ci_pipeline_webhook_branch_property,
    ibm_cd_tekton_pipeline_property.watsonx_orchestrate_agent_id_pipeline_property_ci,
    ibm_cd_tekton_pipeline_property.watsonx_orchestrate_agent_environment_id_pipeline_property_ci,
    ibm_cd_tekton_pipeline_property.watsonx_orchestrate_instance_crn_pipeline_property_ci,
    ibm_cd_tekton_pipeline_property.watsonx_orchestrate_region_pipeline_property_ci,
    ibm_cd_tekton_pipeline_property.watsonx_orchestrate_orchestration_id_pipeline_property_ci,
    ibm_cd_tekton_pipeline_property.watsonx_orchestrate_host_url_pipeline_property_ci,
    ibm_cd_tekton_pipeline_property.resource_group_name_pipeline_property_ci,
    ibm_cd_tekton_pipeline_property.application_flavor_pipeline_property_ci,
    ibm_cd_tekton_pipeline_property.cluster_public_ingress_subdomain_pipeline_property_ci,
    ibm_resource_instance.cd_instance
  ]
  triggers = {
    always_run = timestamp()
  }

  provisioner "local-exec" {
    command = "${path.module}/watson-scripts/webhook-trigger.sh"
    environment = {
      WEBHOOK_URL    = ibm_cd_tekton_pipeline_trigger.ci_pipeline_webhook.webhook_url
      WEBHOOK_SECRET = sensitive(random_string.webhook_secret.result)
    }
    interpreter = ["/bin/bash", "-c"]
    quiet       = true
  }
}
