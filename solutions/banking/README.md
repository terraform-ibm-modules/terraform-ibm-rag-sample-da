Deployable Architecture for Watsonx generative AI customer care application and toolchains - to deploy to Code Engine.

# Inputs affecting behavior

* `watson_discovery_instance_crn` - if provided, a discovery project will be created and sample data from [artifacts/WatsonDiscovery](artifacts/WatsonDiscovery) will be uploaded into a collection. Region and instance GUID are automatically extracted from the CRN.
* `watsonx_machine_learning_instance_crn` - if provided, a COS instance and a project will be created in the referenced WML instance. Region and instance GUID are automatically extracted from the CRN.
* `watsonx_orchestrate_instance_crn` - if provided, the watsonx Orchestrate instance CRN and region are set as CI and CD pipeline properties. Region and instance GUID are automatically extracted from the CRN. When `elastic_instance_crn` is also provided, an agent is created in the instance (see below).
* `elastic_instance_crn` - if provided, the following resources will be provisioned:
  * New index in the Elastic DB
  * Sample data from [bank loan FAQs](artifacts/Elasticsearch/bank-loan-faqs.json) uploaded into the index (can be skipped if `elastic_upload_sample_data = false` )
  * When `watsonx_orchestrate_instance_crn` is also provided: a connection, a knowledge base and an agent in the watsonx Orchestrate instance. The knowledge base is pointed to the Elastic index with the specified credentials (needs Elastic service credentials `wxasst_db_user`). The credentials (`wxasst_db_user`) are used both to perform Elastic actions from terraform and to be stored in the watsonx Orchestrate connection. The agent answers using the knowledge base, and it is deployed to its live environment.
  * The [agent](artifacts/watsonx.Orchestrate/banking-agent.json) and the [knowledge base](artifacts/watsonx.Orchestrate/banking-knowledge-base.json) settings can be adjusted in the artifacts. These replace the watsonx Assistant search skill and [action skill](artifacts/watsonx.Assistant/wxa-conv-srch-es-v1.json) used in previous releases.

The watsonx Orchestrate agent ID and agent environment ID are provided to the CI and CD pipelines as the `watsonx_orchestrate_agent_id` and `watsonx_orchestrate_agent_environment_id` properties, together with `watsonx_orchestrate_instance_crn` and `watsonx_orchestrate_region`. The same values are available in the `watsonx_orchestrate_web_chat_embed` output. If you are upgrading from a release that used watsonx Assistant, see the [migration guide](../../MIGRATION.md).

**NOTE**: the [bank loan FAQs](artifacts/Elasticsearch/bank-loan-faqs.csv) sample data is also available in CSV format which can be converted to json using `csvtojson` tool:
```bash
sudo npm install -g csvtojson
csvtojson ./artifacts/Elasticsearch/bank-loan-faqs.csv > ./artifacts/Elasticsearch/bank-loan-faqs.json
```
