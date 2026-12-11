# `langchainv.retrievers`

Hybrid dense + BM25 lexical retrieval using Reciprocal Rank Fusion (RRF),
metadata predicate filtering, and deterministic chunk provenance.

## Features

- `HybridRetriever`: implements `schema.Retriever`, fusing dense cosine
  similarity and BM25 lexical scoring via `weight / (rrf_k + rank + 1)`.
- Metadata predicates: exact equality plus `$in`, `$gt`, `$gte`, `$lt`, `$lte`,
  `$contains`, and `$exists`.
- Provenance metadata: populates `provenance_doc_id`, `provenance_chunk_index`,
  `provenance_dense_rank`, `provenance_lexical_rank`, `provenance_rrf_score`,
  and `provenance_sources` on every returned document.
