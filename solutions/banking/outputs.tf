output "watsonx_project_id" {
  description = "ID of the created watsonx project."
  value       = local.use_watsonx_machine_learning ? module.configure_wml_project[0].watsonx_project_id : null
}

output "watsonx_project_url" {
  description = "watsonx project ID URL."
  value       = local.use_watsonx_machine_learning ? "${local.watsonx_project_base_url}/projects/${module.configure_wml_project[0].watsonx_project_id}" : null
}

output "watsonx_orchestrate_api_url" {
  description = "watsonx Orchestrate API URL."
  value       = local.use_watsonx_orchestrate ? "https://api.${local.watsonx_orchestrate_instance_region}.watson-orchestrate.cloud.ibm.com/instances/${local.watsonx_orchestrate_instance_guid}" : null
}

output "watson_discovery_api_url" {
  description = "Watson Discovery URL."
  value       = local.use_watson_discovery ? "https:${local.watson_discovery_url}" : null
}

output "cos_instance_crn" {
  description = "Cloud Resource Name (CRN) of the Object Storage instance which is configured with the watsonx project."
  value       = local.use_watsonx_machine_learning ? module.configure_wml_project[0].watson_ml_cos_instance.cos_instance_crn : null
}

output "watsonx_orchestrate_agent_id" {
  description = "watsonx Orchestrate agent ID."
  value       = local.use_orchestrate_agent ? module.configure_watson_orchestrate[0].watsonx_orchestrate_agent_id : null
}

output "watsonx_orchestrate_agent_environment_id" {
  description = "ID of the live environment of the watsonx Orchestrate agent."
  value       = local.use_orchestrate_agent ? module.configure_watson_orchestrate[0].watsonx_orchestrate_agent_environment_id : null
}

output "watsonx_orchestrate_web_chat_embed" {
  description = "Values to use in the watsonx Orchestrate web chat embed of the application."
  value = local.use_orchestrate_agent ? {
    orchestrationID    = module.configure_watson_orchestrate[0].watsonx_orchestrate_orchestration_id
    hostURL            = module.configure_watson_orchestrate[0].watsonx_orchestrate_host_url
    crn                = var.watsonx_orchestrate_instance_crn
    agentId            = module.configure_watson_orchestrate[0].watsonx_orchestrate_agent_id
    agentEnvironmentId = module.configure_watson_orchestrate[0].watsonx_orchestrate_agent_environment_id
  } : null
}

output "watson_discovery_project_id" {
  description = "Watson Discovery Project ID."
  value       = local.use_watson_discovery ? module.configure_discovery_project[0].watson_discovery_project_id : null
}

output "elastic_collection_count" {
  description = "Count of sample data items uploaded to elastic index"
  value       = local.use_elastic_index ? module.configure_elastic_index[0].elastic_upload_count : 0
}

output "cluster_workload_ingress_subdomain" {
  description = "Subdomain of the cluster's public ingress"
  value       = var.cluster_name != null && var.provision_public_ingress ? module.cluster_ingress[0].cluster_workload_ingress_subdomain : null
}

output "sample_app_public_url" {
  description = "URL of the public route of the sample app deployed on ROKS cluster"
  value       = var.cluster_name != null && var.provision_public_ingress ? "https://gen-ai-rag-sample-app-tls-dev.${module.cluster_ingress[0].cluster_workload_ingress_subdomain}" : null
}
