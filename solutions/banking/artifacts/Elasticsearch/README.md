# Elasticsearch Artifacts

Artifacts used to configure the IBM Cloud Databases for Elasticsearch instance that backs the RAG application.

The index and its sample data are created by the [`elastic-index`](../../../../modules/elastic-index) module. The watsonx Orchestrate knowledge base created by the [`watson-orchestrate`](../../../../modules/watson-orchestrate) module reads from the same index.

## Files

### `elastic-index-schema.json`

Field mapping of the index. It is used by the [`elastic-index`](../../../../modules/elastic-index) module to create the index, and by the [`watson-orchestrate`](../../../../modules/watson-orchestrate) module as the field mapping of the knowledge base:

- `url` is mapped to the `source` field (FAQ identifier)
- `body` is mapped to the `text` field (passage content)
- `title` is mapped to the `title` field (question)

The Elasticsearch connection and the messages for the knowledge base are configured in `watsonx.Orchestrate/banking-knowledge-base.json` and the Terraform service binding.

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

Previous releases uploaded the sample documents without a marker and with random IDs. When the DA is applied after an upgrade, the sample documents are uploaded again with deterministic IDs and the `managed_by` marker.

To safely clean up the legacy unmarked sample documents, use [`cleanup-legacy-docs.sh`](cleanup-legacy-docs.sh):

1. **Set connection variables**:
   ```bash
   export ELASTIC_URL="https://<elastic-host>:<port>"
   export ELASTIC_USERNAME="wx_orch_db_user"
   export ELASTIC_INDEX_NAME="<index-name>"
   ```

2. **List unmarked documents**:
   ```bash
   ./cleanup-legacy-docs.sh list
   ```
   This writes all unmarked documents to `legacy-docs.tsv`.

3. **Review `legacy-docs.tsv`**:
   Remove any lines for documents you wish to keep, leaving only the old sample FAQs.

4. **Delete the reviewed documents**:
   ```bash
   ./cleanup-legacy-docs.sh delete
   ```

Alternatively, delete the index directly and apply the DA again (only if the index contains sample data exclusively).
