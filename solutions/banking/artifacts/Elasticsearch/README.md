# Elasticsearch Artifacts

Artifacts used to configure the IBM Cloud Databases for Elasticsearch instance that backs the RAG application.

The index and its sample data are created by the `configure_elastic_index` module. The watsonx Orchestrate knowledge base created by the `watson-orchestrate` module reads from the same index.

## Files

### `elastic-index-schema.json`

Field mapping of the index. It is used by the `elastic-index` module to create the index, and by the `watson-orchestrate` module as the field mapping of the knowledge base:

- `url` is mapped to the `source` field (FAQ identifier)
- `body` is mapped to the `text` field (passage content)
- `title` is mapped to the `title` field (question)

This file replaces `watsonx.Assistant/elastic-search-skill.json`. The Elasticsearch connection and the messages that the file used to hold for the watsonx Assistant search skill are now set in `watsonx.Orchestrate/banking-knowledge-base.json` and the Terraform service binding.

### `bank-loan-faqs.json`

Sample FAQ data uploaded to the index when `elastic_upload_sample_data = true` (default). Each entry has `source` (FAQ identifier, for example `FAQ-5`), `title` (question) and `text` (answer).

The module adds a `managed_by` field to every uploaded document and uses a deterministic ID (`rag-sample-da-<position>`), so that uploading the data again replaces the documents instead of duplicating them. The number of documents reported by the DA, and the documents removed when the sample data is removed, only include the documents with this marker. Documents added to the index by other means are not counted and not deleted. When upgrading from a release that uploaded the sample data without the marker, the old copies of the sample entries are replaced.

### `bank-loan-faqs.csv`

The same data in CSV format. Not used by Terraform. It can be converted to JSON with the `csvtojson` tool:

```bash
sudo npm install -g csvtojson
csvtojson ./bank-loan-faqs.csv > ./bank-loan-faqs.json
```
