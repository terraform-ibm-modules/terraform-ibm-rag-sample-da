
> Artifacts for watsonx.ai

The RAG application pattern artifacts include Project Template that must be set up in a watsonx Project. It is used for development/testing of Prompts and then deployed to a Deployment space for inferencing and integration with watsonx.governance.

APIs are needed to create the watsonx Project with artifacts and to deploy them. The watsonx APIs must use the Bearer Token of the "application owner" user. This user was created earlier and the API key stored in Secrets Manager. Use the API key to get Bearer Token from IAM endpoint. Use the Bearer Token to call the APIs.
Reference:
https://cloud.ibm.com/docs/account?topic=account-iamtoken_from_apikey

1.	Create user profile in watsonx
- Create profile for the "application owner" user that was created before by the Users and Secrets DA
- https://github.ibm.com/dap/dap-planning/issues/32444#issuecomment-73563335

2.	Create watsonx Project with artifacts
- Associate Object Storage and Machine Learning
- Add the RAG enabler pattern assets - Project Template, data sets etc. to the watsonx Project.
- https://github.ibm.com/dap/dap-planning/issues/32968

3.	Deploy the Project Template to Deployment Space
- Get the private and public endpoints for inferencing deployment
- https://github.ibm.com/dap/dap-planning/issues/32969





> Artifacts for Watson Discovery

The RAG application pattern artifacts include documents uploaded andindexed in Watson Discovery. Content/passages from these documents
is retrieved by the custom extension of the application.

APIs are needed to create the Watson Discovery artifacts.

1.	Create Discovery Project
- https://cloud.ibm.com/apidocs/discovery-data#createproject

2.	Create Collection in the Project
- https://cloud.ibm.com/apidocs/discovery-data#createcollection

3.	Import training model to the Collection
File: WatsonDiscoveryModel.sdumodel
- Details TBD. Currently manual step. Does not appear to have API.

4.	Add/Upload PDF files to the collections
- https://cloud.ibm.com/apidocs/discovery-data#adddocument
- Documents: FAQ-1.pdf...FAQ-7.pdf (7 documents)

5.	Get the URL/Instance ID, Project and Collection ID
- Captured from the steps done before





> Artifacts for watsonx Orchestrate

The RAG application pattern artifacts for watsonx Orchestrate are in the `watsonx.Orchestrate` folder:

- `banking-agent.json` - description and instructions of the agent that drives the chat conversations
- `banking-agent-no-knowledge-base.json` - the agent used when no Elastic instance is provided
- `banking-knowledge-base.json` - knowledge base settings (generated messages, citation title). The Elastic index connection is added by the `watson-orchestrate` module

The `watson-orchestrate` module creates them using the watsonx Orchestrate REST API with the Bearer Token of the administrative DA user (the API key is exchanged with the IAM endpoint):

1. Create a connection with the Elastic endpoint, credentials and CA certificate. The configuration and the credentials are set for both the draft and the live environment, because the deployed agent uses the live ones
2. Create the knowledge base that points to the Elastic index, validate the connection and wait until the knowledge base is ready
3. Create the agent that uses the knowledge base
4. Deploy the agent to the live environment, and get the agent ID and the live environment ID for the web chat embed

Steps 1 and 2 are skipped when no Elastic instance is provided.

> Artifacts for watsonx Assistant (previous releases)

The `watsonx.Assistant` folder keeps the action skill exports used by previous releases (`wxa-conv-srch-es-v1.json`, `cc-bank-loan-v1-action.json`). They are not deployed. They document the previous conversation flows, and can be imported into an Assistant created manually in the watsonx Orchestrate Assistant builder. The watsonx Assistant APIs can't be used with watsonx Orchestrate instances.

The Elastic index artifacts (field mapping and sample FAQ data) are in the `Elasticsearch` folder.
