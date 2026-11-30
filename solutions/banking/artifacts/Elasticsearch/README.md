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

1. Set the connection details and a helper that calls Elasticsearch. Use the Elastic service credentials (for example `wxasst_db_user`), the CA certificate of the instance and the index name (the `elastic_index_name` input in lower case, with the `prefix` and a hyphen in front of it when a prefix is set). The password is read without being shown or stored in the shell history (the prompt does not echo what you type):

   ```bash
   export ELASTIC_URL="https://<elastic-host>:<port>" ELASTIC_USERNAME="wxasst_db_user" ELASTIC_INDEX_NAME="<index-name>"
   read -rs ELASTIC_PASSWORD
   es() { curl -sS --cacert ca.pem --config <(printf 'user = "%s:%s"\n' "$ELASTIC_USERNAME" "$ELASTIC_PASSWORD") -H 'Content-Type: application/json' "$@"; }
   ```

2. List all the documents that have no marker and save them to a file for review. The request returns one page at a time, so the loop reads every page until there are no more results:

   ```bash
   : > legacy-docs.tsv
   from=0
   while :; do
     page=$(es "$ELASTIC_URL/$ELASTIC_INDEX_NAME/_search" -d "{\"from\": $from, \"size\": 100, \"sort\": [\"_doc\"], \"_source\": [\"source\", \"title\"], \"query\": {\"bool\": {\"must_not\": [{\"exists\": {\"field\": \"managed_by\"}}]}}}")
     n=$(jq '.hits.hits | length' <<< "$page")
     [ "$n" -gt 0 ] || break
     jq -r '.hits.hits[] | [._id, ._source.source, ._source.title] | @tsv' <<< "$page" >> legacy-docs.tsv
     from=$((from + n))
   done
   wc -l legacy-docs.tsv
   ```

   A search can return at most 10,000 documents this way (the `index.max_result_window` setting). If the index has more unmarked documents, delete the old sample documents in several rounds, or use a point in time with `search_after` instead.

3. Review `legacy-docs.tsv`. Each line is the ID, the `source` and the `title` of one document. Remove every line of a document that you want to keep, so that only the old sample FAQs (for example `FAQ-5`) remain. Check the number of lines against the number of unmarked documents that Elasticsearch reports:

   ```bash
   es "$ELASTIC_URL/$ELASTIC_INDEX_NAME/_count" -d '{"query": {"bool": {"must_not": [{"exists": {"field": "managed_by"}}]}}}'
   ```

4. Delete exactly the documents that are left in the file. The request uses the document IDs from the file, and it never matches a document that has the marker:

   ```bash
   jq -Rn '[inputs | split("\t")[0]] | {query: {bool: {filter: [{ids: {values: .}}], must_not: [{exists: {field: "managed_by"}}]}}}' < legacy-docs.tsv \
     | es -X POST "$ELASTIC_URL/$ELASTIC_INDEX_NAME/_delete_by_query?conflicts=proceed&refresh=true" --data-binary @-
   ```

   The response has the number of deleted documents (`deleted`). It must be the number of lines in `legacy-docs.tsv`. When you are done, remove the file and unset the password with `rm legacy-docs.tsv; unset ELASTIC_PASSWORD`.

Alternatively, delete the index and apply the DA again, which creates the index and uploads the marked documents. Do this only if the index holds nothing but the sample data.
