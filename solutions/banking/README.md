Deployable Architecture for Watsonx generative AI customer care application and toolchains - to deploy to Code Engine.

# Inputs affecting behavior

* `watson_discovery_instance_crn` - if provided, a discovery project will be created and sample data from [artifacts/WatsonDiscovery](artifacts/WatsonDiscovery) will be uploaded into a collection. Region and instance GUID are automatically extracted from the CRN.
* `watsonx_machine_learning_instance_crn` - if provided, a COS instance and a project will be created in the referenced WML instance. Region and instance GUID are automatically extracted from the CRN.
* `watsonx_orchestrate_instance_crn` - required. The CRN of the watsonx Orchestrate instance. Region, account ID and instance GUID are automatically extracted from the CRN. An agent is created and deployed to its live environment in the instance (see below), and the instance CRN and region are set as CI and CD pipeline properties.
* `elastic_instance_crn` - if provided, the following resources will be provisioned:
  * New index in the Elastic DB
  * Sample data from [bank loan FAQs](artifacts/Elasticsearch/bank-loan-faqs.json) uploaded into the index (can be skipped if `elastic_upload_sample_data = false` ). The documents are marked with a `managed_by` field and have deterministic IDs. Only these documents are counted and removed by the DA, other documents in the same index are never deleted.
  * A connection and a knowledge base in the watsonx Orchestrate instance. The knowledge base is pointed to the Elastic index with the specified credentials (needs Elastic service credentials `wxasst_db_user`). The credentials (`wxasst_db_user`) are used both to perform Elastic actions from terraform and to be stored in the watsonx Orchestrate connection, for both the draft and the live environment. The agent answers using the knowledge base.
  * The [agent](artifacts/watsonx.Orchestrate/banking-agent.json) and the [knowledge base](artifacts/watsonx.Orchestrate/banking-knowledge-base.json) settings can be adjusted in the artifacts. These replace the watsonx Assistant search skill and [action skill](artifacts/watsonx.Assistant/wxa-conv-srch-es-v1.json) used in previous releases.
  * Without `elastic_instance_crn` the agent is still created, but without a knowledge base. It uses the [instructions without a knowledge base](artifacts/watsonx.Orchestrate/banking-agent-no-knowledge-base.json) and can not answer product questions.

The watsonx Orchestrate agent ID and agent environment ID are provided to the CI and CD pipelines as the `watsonx_orchestrate_agent_id` and `watsonx_orchestrate_agent_environment_id` properties, together with `watsonx_orchestrate_instance_crn`, `watsonx_orchestrate_region`, `watsonx_orchestrate_orchestration_id` and `watsonx_orchestrate_host_url`. The same values are available in the `watsonx_orchestrate_web_chat_embed` output, which also has the `deploymentPlatform` (`ibmcloud`) of the embedded chat. The application has to use the watsonx Orchestrate web chat embed instead of the watsonx Assistant web chat. If you are upgrading from a release that used watsonx Assistant, see the [migration guide](../../MIGRATION.md).

## watsonx Orchestrate resources and ownership

The IDs of the agent, the knowledge base and the connection created by the DA are stored in the Terraform state. Update, refresh and destroy use only these IDs, so resources that were not created by this deployment are never modified or deleted.

* If a resource with the same name already exists in the watsonx Orchestrate instance and was not created by this deployment, the deployment fails with a naming conflict. Delete or rename the resource, or use a different `prefix`. The prefix is optional, so to deploy more than one instance of this DA to the same watsonx Orchestrate instance, use a different prefix for each.
* The resources are marked in their description with the ID of the deployment. If a deployment is interrupted after resources were created, they are adopted by the next apply because of the marker. If the run fails, the resources it has just created are removed.
* The API key and the Elastic credentials are not ignored in the state. After a rotation, `terraform apply` updates the credentials in the connection without replacing the agent.
* Changing `watsonx_orchestrate_instance_crn` replaces the configuration instead of updating it. The agent, knowledge base and connection are first deleted from the previous instance, using the endpoint and credentials stored in the state, and then created in the new instance. If the previous instance no longer exists or the stored API key was revoked, the delete fails. In that case remove the resource from the state first (`terraform state rm 'module.configure_watson_orchestrate.shell_script.watson_orchestrate'`) and delete the leftovers from the previous instance manually.
* On every refresh, the DA checks that the agent exists, that it is deployed to the live environment, that it uses the knowledge base, that the connection and its draft and live credentials exist, and that the knowledge base is ready and uses the Elastic index. If anything is missing, the next apply repairs it and keeps the resources that are still there. For example, if only the agent was deleted, a new agent is created that uses the existing knowledge base and connection.

**NOTE**: the [bank loan FAQs](artifacts/Elasticsearch/bank-loan-faqs.csv) sample data is also available in CSV format which can be converted to json using `csvtojson` tool:
```bash
sudo npm install -g csvtojson
csvtojson ./artifacts/Elasticsearch/bank-loan-faqs.csv > ./artifacts/Elasticsearch/bank-loan-faqs.json
```
