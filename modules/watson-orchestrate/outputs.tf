output "watsonx_orchestrate_agent_id" {
  value       = shell_script.watson_orchestrate.output.agent_id
  description = "The ID of the watsonx Orchestrate agent that's created."
}

output "watsonx_orchestrate_agent_environment_id" {
  value       = shell_script.watson_orchestrate.output.agent_environment_id
  description = "The ID of the live environment of the watsonx Orchestrate agent that's created."
}

output "watsonx_orchestrate_knowledge_base_id" {
  value       = try(shell_script.watson_orchestrate.output.knowledge_base_id, "") != "" ? shell_script.watson_orchestrate.output.knowledge_base_id : null
  description = "The ID of the watsonx Orchestrate knowledge base that's created. Null when no Elastic instance is configured."
}

output "watsonx_orchestrate_orchestration_id" {
  value       = "${var.watsonx_orchestrate_account_id}_${var.watsonx_orchestrate_instance_guid}"
  description = "The orchestration ID to use in the watsonx Orchestrate web chat embed."
}

output "watsonx_orchestrate_host_url" {
  value       = "https://${var.watsonx_orchestrate_region}.watson-orchestrate.cloud.ibm.com"
  description = "The host URL to use in the watsonx Orchestrate web chat embed."
}

output "watsonx_orchestrate_api_url" {
  value       = local.orchestrate_api_url
  description = "The watsonx Orchestrate REST API base URL."
}
