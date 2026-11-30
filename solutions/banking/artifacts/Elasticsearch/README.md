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

The module adds a `managed_by` field to every uploaded document and uses a deterministic ID (`rag-sample-da-<position>`), so that uploading the data again replaces the documents instead of duplicating them. The number of documents reported by the DA, and the documents removed when the sample data is removed, only include the documents with this marker. Documents added to the index by other means are not counted and not deleted.

### `bank-loan-faqs.csv`

The same data in CSV format. Not used by Terraform. It can be converted to JSON with the `csvtojson` tool:

```bash
sudo npm install -g csvtojson
csvtojson ./bank-loan-faqs.csv > ./bank-loan-faqs.json
```

## Upgrading from a release without the `managed_by` marker

Previous releases uploaded the sample documents without a marker and with random IDs. There is no reliable way to tell these documents from documents that were added to the index by other means, so the DA never removes them automatically.

When the DA is applied after the upgrade, the sample documents are uploaded again with the marker. The index then holds both copies of the sample FAQs, and the knowledge base can return both. To remove the old copies, run this one-time procedure after the upgrade.

1. Set the connection details. Use the Elastic service credentials (for example `wxasst_db_user`), the CA certificate of the instance and the index name (the `elastic_index_name` input in lower case, with the `prefix` and a hyphen in front of it when a prefix is set). Keep the credentials out of your shell history, for example by reading them from a protected file or a vault.
2. List the documents that have no marker, and check that they are the ones to remove. Only continue when every document returned is an old sample FAQ:

   ```bash
   curl --cacert ca.pem --user "$ELASTIC_USERNAME" \
     -H 'Content-Type: application/json' \
     "$ELASTIC_URL/$ELASTIC_INDEX_NAME/_search?size=200" \
     -d '{"query": {"bool": {"must_not": [{"exists": {"field": "managed_by"}}]}}, "_source": ["source", "title"]}'
   ```

3. Remove them, restricting the request to the unmarked documents that you checked in the previous step. To keep documents of your own, add a condition to the query (for example a `terms` filter on the sample `source` values `FAQ-*` that you reviewed):

   ```bash
   curl --cacert ca.pem --user "$ELASTIC_USERNAME" -X POST \
     -H 'Content-Type: application/json' \
     "$ELASTIC_URL/$ELASTIC_INDEX_NAME/_delete_by_query?conflicts=proceed&refresh=true" \
     -d '{"query": {"bool": {"must_not": [{"exists": {"field": "managed_by"}}]}}}'
   ```

   Run step 3 only when step 2 listed nothing but old sample FAQs. Otherwise narrow the query so that it matches only those documents.

Alternatively, delete the index and apply the DA again, which creates the index and uploads the marked documents. Do this only if the index holds nothing but the sample data.
