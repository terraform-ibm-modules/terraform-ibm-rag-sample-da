variable "ibmcloud_api_key" {
  description = "The IBM Cloud platform API key needed to deploy IAM enabled resources."
  type        = string
  sensitive   = true
}
variable "provider_visibility" {
  description = "Set the visibility value for the IBM terraform provider. Supported values are `public`, `private`, `public-and-private`. [Learn more](https://registry.terraform.io/providers/IBM-Cloud/ibm/latest/docs/guides/custom-service-endpoints)."
  type        = string
  # Defaulting this to public to workaround https://github.com/IBM-Cloud/terraform-provider-ibm/issues/5828
  default = "public"

  validation {
    condition     = contains(["public", "private", "public-and-private"], var.provider_visibility)
    error_message = "Invalid visibility option. Allowed values are 'public', 'private', or 'public-and-private'."
  }
}
variable "watsonx_admin_api_key" {
  default     = null
  description = "Used to call watsonx APIs to configure the user and the project."
  sensitive   = true
  type        = string
}

variable "prefix" {
  description = "The prefix to add to all resources that are created (e.g `prod`, `test`, `dev`). To skip using a prefix, set this value to `null` or an empty string. [Learn more](https://terraform-ibm-modules.github.io/documentation/#/prefix.md)."
  nullable    = true
  type        = string

  validation {
    # - null and empty string is allowed
    # - Must not contain consecutive hyphens (--): length(regexall("--", var.prefix)) == 0
    # - Starts with a lowercase letter: [a-z]
    # - Contains only lowercase letters (a–z), digits (0–9), and hyphens (-)
    # - Must not end with a hyphen (-): [a-z0-9]
    condition = (var.prefix == null || var.prefix == "" ? true :
      alltrue([
        can(regex("^[a-z][-a-z0-9]*[a-z0-9]$", var.prefix)),
        length(regexall("--", var.prefix)) == 0
      ])
    )
    error_message = "Prefix must begin with a lowercase letter and may contain only lowercase letters, digits, and hyphens '-'. It must not end with a hyphen('-'), and cannot contain consecutive hyphens ('--')."
  }

  validation {
    # must not exceed 16 characters in length
    condition     = var.prefix == null || var.prefix == "" ? true : length(var.prefix) <= 16
    error_message = "Prefix must not exceed 16 characters."
  }
}

variable "use_existing_resource_group" {
  type        = bool
  description = "Whether to use an existing resource group."
  default     = false
}

variable "resource_group_name" {
  default     = null
  description = "Name of the IBM Cloud resource group in which resources should be created"
  type        = string
}

variable "toolchain_region" {
  description = "The region where the toolchains previously created reside"
  type        = string
}

variable "toolchain_resource_group" {
  description = "The resource group where the toolchains previously created reside"
  type        = string
}

variable "create_continuous_delivery_service_instance" {
  description = "Choose whether to install a Continuous Delivery service instance or not"
  type        = bool
  default     = true
}

variable "ci_pipeline_id" {
  description = "ID of the CI pipeline"
  type        = string
}

variable "cd_pipeline_id" {
  description = "ID of the CD pipeline"
  type        = string
}

variable "inventory_repo_url" {
  description = "URL of the inventory repository"
  type        = string
  default     = null
}

variable "watsonx_orchestrate_instance_crn" {
  description = "Cloud Resource Name (CRN) of the watsonx Orchestrate service instance. If provided, Orchestrate instance ID and region will be set as pipeline properties."
  type        = string
  default     = null
  validation {
    condition = anytrue([
      var.watsonx_orchestrate_instance_crn == null,
      can(regex("^crn:v\\d+:[^:]*:[^:]*:watsonx-orchestrate:[^:]*:[^:]*:[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}::$", var.watsonx_orchestrate_instance_crn))
    ])
    error_message = "The value provided for 'watsonx_orchestrate_instance_crn' is not valid. The CRN must refer to a watsonx Orchestrate service instance. [Learn more](https://cloud.ibm.com/apidocs/watsonx-orchestrate)"
  }
}

variable "watsonx_orchestrate_integration_id" {
  description = "ID of the watsonx Orchestrate web chat integration (agent environment ID). If provided, it will be set as a pipeline property."
  type        = string
  default     = null
}

variable "watson_discovery_instance_crn" {
  description = "Cloud Resource Name (CRN) of the Watson Discovery service instance. If provided, Discovery integration is enabled."
  type        = string
  default     = null
  validation {
    condition = anytrue([
      var.watson_discovery_instance_crn == null,
      can(regex("^crn:v\\d+:[^:]*:[^:]*:discovery:[^:]*:[^:]*:[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}::$", var.watson_discovery_instance_crn))
    ])
    error_message = "The value provided for 'watson_discovery_instance_crn' is not valid."
  }
}

##############################################################################################################
# watsonx Machine Learning Instance Variables
##############################################################################################################

variable "watsonx_machine_learning_instance_crn" {
  description = "Cloud Resource Name (CRN) of the watsonx Machine Learning instance."
  type        = string
  default     = null # WML usage is optional, elastic can be used instead
  validation {
    condition = anytrue([
      var.watsonx_machine_learning_instance_crn == null,
      can(regex("^crn:v\\d+:[^:]*:[^:]*:pm-20:[^:]*:[^:]*:[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}::$", var.watsonx_machine_learning_instance_crn))
    ])
    error_message = "The value provided for 'watsonx_machine_learning_instance_crn' is not valid."
  }
}

##############################################################################################################
# watsonx Project Variables
##############################################################################################################

variable "watson_project_name" {
  description = "watsonx project name"
  type        = string
  default     = "RAG-sample-project"
}

variable "watson_project_sensitive" {
  description = "Mark watsonx project as sensitive"
  type        = bool
  default     = false
}

variable "cos_kms_crn" {
  description = "Cloud Resource Name (CRN) of the Key Protect service instance used to encrypt the Object Storage buckets used by the watsonx projects."
  type        = string
  default     = null

  validation {
    condition = anytrue([
      can(regex("^crn:(.*:){3}kms:(.*:){2}[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}::$", var.cos_kms_crn)),
      var.cos_kms_crn == null,
    ])
    error_message = "The value provided for 'cos_kms_crn' is not valid."
  }
}

variable "cos_kms_key_crn" {
  description = "Cloud Resource Name (CRN) of the Key Protect key used to encrypt the Object Storage buckets used by the watsonx projects. If not set, then the cos_kms_new_key_name must be specified."
  type        = string
  default     = null
}

variable "cos_kms_new_key_name" {
  description = "Name of the Key Protect key to create for encrypting the Object Storage buckets used by the watsonx projects."
  type        = string
  default     = ""
}

variable "cos_kms_ring_id" {
  description = "The identifier of the Key Protect ring to create the cos_kms_new_key_name into. If it is not set, then the new key will be created in the default ring."
  type        = string
  default     = null
}

variable "elastic_instance_crn" {
  description = "Cloud Resource Name (CRN) of the Elastic ICD instance."
  type        = string
  default     = null # Elastic usage is optional
}

variable "elastic_credentials_name" {
  description = "Name of service credentials used to access Elastic instance"
  type        = string
  default     = "wxasst_db_user"
}

variable "elastic_index_name" {
  description = "Name of index in Elastic instance"
  type        = string
  default     = "sample-rag-app-content"
}

variable "elastic_upload_sample_data" {
  description = "Upload sample artifacts to elastic index"
  type        = bool
  default     = true
}

variable "signing_key" {
  description = "Signing GPG key. If it is not provided by the user, then automation will create one. "
  type        = string
  sensitive   = true
  default     = null
}

variable "gpg_name" {
  type        = string
  description = "The name to be associated with the GPG key. Required when `signing_key` is not provided by the user. Ignored if `signing_key` is set."
  default     = "IBMer"

  validation {
    condition     = !local.generate_signing_key || (var.gpg_name != null && var.gpg_name != "")
    error_message = "`gpg_name` must be provided when `signing_key` is not set."
  }
}

variable "gpg_email" {
  type        = string
  description = "The email address associated with the GPG key. Required when `signing_key` is not provided by the user. Ignored if `signing_key` is set."
  default     = "ibmer@ibm.com"

  validation {
    condition     = !local.generate_signing_key || (var.gpg_email != null && var.gpg_email != "")
    error_message = "`gpg_email` must be provided when `signing_key` is not set."
  }
}

variable "create_secrets" {
  description = "Create Secrets in the existing Secrets Manager instance."
  type        = bool
  default     = true
}

variable "secrets_manager_endpoint_type" {
  type        = string
  description = "The endpoint type to communicate with the provided secrets manager instance. Possible values are `public` or `private`"
  default     = "private"
  validation {
    condition     = contains(["private", "public"], var.secrets_manager_endpoint_type)
    error_message = "The specified service endpoint is not valid. Supported options are public, or private."
  }
}

variable "secrets_manager_instance_crn" {
  description = "Cloud Resource Name (CRN) of the Secrets Manager instance where the API key and signing key will be stored."
  type        = string
  validation {
    condition     = can(regex("^crn:v\\d+:[^:]*:[^:]*:secrets-manager:[^:]*:[^:]*:[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}::$", var.secrets_manager_instance_crn))
    error_message = "The value provided for 'secrets_manager_instance_crn' is not valid."
  }
}

variable "secrets_manager_resource_group_name" {
  description = "The resource group name of the Secrets Manager instance."
  type        = string
  nullable    = false
}

variable "trigger_ci_pipeline_run" {
  description = "Whether to trigger the CI pipeline to build and deploy the application when deploying this solution"
  type        = bool
  default     = true
}

variable "cluster_name" {
  description = "Cluster name"
  type        = string
  default     = null
}

# Need to have the count of zones to determine how many rules to add to the ACL for public ingress
variable "cluster_zone_count" {
  description = "Number of zones the cluster nodes are deployed in"
  type        = number
  default     = 2
}

variable "provision_public_ingress" {
  description = "Provision a public ingress controller with an Application Load Balancer for the sample app"
  type        = bool
  default     = true
}
