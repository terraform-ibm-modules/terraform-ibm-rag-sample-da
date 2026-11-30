variable "prefix" {
  description = "Prefix for resources to be created. To not use any prefix value, you can set this value to `null` or an empty string."
  type        = string
  nullable    = true
}

variable "watsonx_admin_api_key" {
  description = "API key to create resources with"
  type        = string
  sensitive   = true
}

variable "watsonx_orchestrate_instance_guid" {
  description = "GUID of the watsonx Orchestrate service instance"
  type        = string
}

variable "watsonx_orchestrate_region" {
  description = "Region of the watsonx Orchestrate service instance"
  type        = string
}

variable "watsonx_orchestrate_account_id" {
  description = "ID of the IBM Cloud account that owns the watsonx Orchestrate service instance"
  type        = string
}

variable "agent_spec" {
  description = "Agent configuration in JSON format: `description`, `instructions` and an optional `llm`. When `llm` is not set the default model of the instance is used."
  type        = string
}

variable "knowledge_base_spec" {
  description = "Knowledge base configuration in JSON format: `description` and `conversational_search_tool` settings. The Elastic index connection is added by the module."
  type        = string
}

variable "elastic_service_binding" {
  description = "Endpoint and credentials for Elastic instance"
  type = object({
    url            = string
    username       = string
    password       = string
    ca_data_base64 = string
  })
}

variable "elastic_index_name" {
  description = "Elastic index name"
  type        = string
}

variable "elastic_field_mapping" {
  description = "Mapping of the Elastic index fields to the `title`, `body` and `url` of the search results, in JSON format"
  type        = string
  default     = "{\"title\":\"title\",\"body\":\"text\",\"url\":\"source\"}"
}
