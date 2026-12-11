// Package retrievers implements hybrid dense + BM25 lexical retrieval with
// Reciprocal Rank Fusion (RRF), metadata filter predicates, and chunk provenance.
module retrievers

import context
import json2
import math
import sync
import langchainv.embeddings
import langchainv.schema

const default_max_chunks = 10000

// HybridConfig configures BM25 parameters, RRF fusion weights, and capacity bounds.
@[params]
pub struct HybridConfig {
pub:
	rrf_k          f64 = 60.0
	dense_weight   f64 = 1.0
	lexical_weight f64 = 1.0
	default_k      int = 5
	bm25_k1        f64 = 1.5
	bm25_b         f64 = 0.75
	max_chunks     int = default_max_chunks
}

// IndexedChunk represents one stored document chunk with provenance and optional vector.
pub struct IndexedChunk {
pub:
	doc_id      string
	chunk_index int
	document    schema.Document
	vector      []f32
}

struct StoredChunk {
	doc_id      string
	chunk_index int
	document    schema.Document
	vector      []f32
	tf          map[string]int
	token_len   int
}

@[heap]
struct HybridState {
	config   HybridConfig
	embedder ?embeddings.Embedder
mut:
	mutex        sync.Mutex
	chunks       []StoredChunk
	df           map[string]int
	total_tokens int
	next_id      u64
}

// HybridRetriever fuses dense cosine similarity and BM25 lexical scoring via RRF
// and implements schema.Retriever.
pub struct HybridRetriever {
	state &HybridState
}

// new_hybrid_retriever creates a bounded hybrid retriever with an optional embedder.
pub fn new_hybrid_retriever(embedder ?embeddings.Embedder, config HybridConfig) !HybridRetriever {
	if config.rrf_k <= 0 {
		return error('rrf_k must be positive')
	}
	if config.dense_weight < 0 || config.lexical_weight < 0 {
		return error('fusion weights cannot be negative')
	}
	if config.dense_weight == 0 && config.lexical_weight == 0 {
		return error('at least one of dense_weight or lexical_weight must be positive')
	}
	if config.default_k <= 0 || config.max_chunks <= 0 {
		return error('default_k and max_chunks must be positive')
	}
	if config.bm25_k1 < 0 || config.bm25_b < 0 || config.bm25_b > 1.0 {
		return error('bm25_k1 must be non-negative and bm25_b must be in [0, 1]')
	}
	return HybridRetriever{
		state: &HybridState{
			config:   config
			embedder: embedder
		}
	}
}

// add_documents embeds (when an embedder is configured) and indexes documents for hybrid retrieval.
pub fn (retriever HybridRetriever) add_documents(mut ctx context.Context, documents []schema.Document) ![]string {
	ctx_err := ctx.err()
	if ctx_err !is none {
		return ctx_err
	}
	if documents.len == 0 {
		return []string{}
	}
	mut vectors := [][]f32{}
	if embedder := retriever.state.embedder {
		texts := documents.map(it.page_content)
		vectors = embedder.embed_documents(mut ctx, texts)!
		if vectors.len != documents.len {
			return error('embedder returned ${vectors.len} vectors for ${documents.len} documents')
		}
	}
	mut chunks := []IndexedChunk{cap: documents.len}
	mut ids := []string{cap: documents.len}
	mut s := retriever.state
	s.mutex.lock()
	if s.chunks.len + documents.len > s.config.max_chunks {
		s.mutex.unlock()
		return error('hybrid retriever exceeds max_chunks limit of ${s.config.max_chunks}')
	}
	for i, doc in documents {
		mut doc_id := if id_val := doc.metadata['doc_id'] {
			id_val.str()
		} else {
			''
		}
		if doc_id == '' {
			s.next_id++
			doc_id = 'chunk-${s.next_id}'
		}
		chunk_idx := if idx_val := doc.metadata['chunk_index'] {
			int(idx_val.int())
		} else {
			i
		}
		vec := if vectors.len > 0 {
			vectors[i]
		} else {
			doc.embedding
		}
		ids << doc_id
		chunks << IndexedChunk{
			doc_id:      doc_id
			chunk_index: chunk_idx
			document:    doc
			vector:      vec
		}
	}
	s.mutex.unlock()
	retriever.index_chunks(chunks)!
	return ids
}

// add_chunks indexes caller-supplied chunks with precomputed vectors and provenance.
pub fn (retriever HybridRetriever) add_chunks(chunks []IndexedChunk) ! {
	if chunks.len == 0 {
		return
	}
	retriever.index_chunks(chunks)!
}

fn (retriever HybridRetriever) index_chunks(chunks []IndexedChunk) ! {
	mut s := retriever.state
	s.mutex.lock()
	defer {
		s.mutex.unlock()
	}
	if s.chunks.len + chunks.len > s.config.max_chunks {
		return error('hybrid retriever exceeds max_chunks limit of ${s.config.max_chunks}')
	}
	for chunk in chunks {
		if chunk.doc_id.trim_space() == '' {
			return error('indexed chunk doc_id cannot be empty')
		}
		tokens := tokenize(chunk.document.page_content)
		mut tf := map[string]int{}
		for tok in tokens {
			tf[tok] = tf[tok] + 1
		}
		for term, _ in tf {
			s.df[term] = s.df[term] + 1
		}
		s.total_tokens += tokens.len
		s.chunks << StoredChunk{
			doc_id:      chunk.doc_id
			chunk_index: chunk.chunk_index
			document:    chunk.document
			vector:      chunk.vector.clone()
			tf:          tf
			token_len:   tokens.len
		}
	}
}

struct RankedHit {
	idx   int
	score f64
}

// get_relevant_documents runs BM25 + dense retrieval and fuses ranks via Reciprocal Rank Fusion.
pub fn (retriever HybridRetriever) get_relevant_documents(mut ctx context.Context, query string, options schema.RetrievalOptions) ![]schema.Document {
	ctx_err := ctx.err()
	if ctx_err !is none {
		return ctx_err
	}
	k := if options.k > 0 { options.k } else { retriever.state.config.default_k }
	if k <= 0 {
		return []schema.Document{}
	}
	mut query_vec := []f32{}
	if retriever.state.config.dense_weight > 0 {
		if embedder := retriever.state.embedder {
			query_vec = embedder.embed_query(mut ctx, query)!
		}
	}
	return retriever.search_with_query_vector(query, query_vec, k, options.filter)
}

// search_with_query_vector runs hybrid RRF retrieval with an explicit query embedding vector.
pub fn (retriever HybridRetriever) search_with_query_vector(query string, query_vec []f32, k int, filter map[string]json2.Any) ![]schema.Document {
	if k <= 0 {
		return []schema.Document{}
	}
	mut s := retriever.state
	s.mutex.lock()
	chunks := s.chunks.clone()
	df := s.df.clone()
	total_tokens := s.total_tokens
	cfg := s.config
	s.mutex.unlock()

	if chunks.len == 0 {
		return []schema.Document{}
	}
	avg_dl := if chunks.len > 0 { f64(total_tokens) / f64(chunks.len) } else { 1.0 }
	query_terms := tokenize(query)

	mut filtered_indices := []int{}
	for idx, chunk in chunks {
		if matches_metadata_filter(chunk.document.metadata, filter) {
			filtered_indices << idx
		}
	}
	if filtered_indices.len == 0 {
		return []schema.Document{}
	}

	mut lexical_hits := []RankedHit{}
	if cfg.lexical_weight > 0 && query_terms.len > 0 {
		for idx in filtered_indices {
			score := bm25_score(chunks[idx], query_terms, df, chunks.len, avg_dl, cfg.bm25_k1,
				cfg.bm25_b)
			if score > 0 {
				lexical_hits << RankedHit{
					idx:   idx
					score: score
				}
			}
		}
		lexical_hits.sort(a.score > b.score)
	}

	mut dense_hits := []RankedHit{}
	if cfg.dense_weight > 0 && query_vec.len > 0 {
		for idx in filtered_indices {
			if chunks[idx].vector.len == 0 {
				continue
			}
			sim := embeddings.cosine_similarity(query_vec, chunks[idx].vector)!
			dense_hits << RankedHit{
				idx:   idx
				score: f64(sim)
			}
		}
		dense_hits.sort(a.score > b.score)
	}

	mut dense_ranks := map[int]int{}
	for rank, hit in dense_hits {
		dense_ranks[hit.idx] = rank
	}
	mut lexical_ranks := map[int]int{}
	for rank, hit in lexical_hits {
		lexical_ranks[hit.idx] = rank
	}

	mut fused := []RankedHit{}
	for idx in filtered_indices {
		mut score := f64(0)
		if rank := dense_ranks[idx] {
			score += cfg.dense_weight / (cfg.rrf_k + f64(rank) + 1.0)
		}
		if rank := lexical_ranks[idx] {
			score += cfg.lexical_weight / (cfg.rrf_k + f64(rank) + 1.0)
		}
		if score > 0 {
			fused << RankedHit{
				idx:   idx
				score: score
			}
		}
	}
	fused.sort(a.score > b.score)

	limit := if k < fused.len { k } else { fused.len }
	mut out := []schema.Document{cap: limit}
	for i in 0 .. limit {
		hit := fused[i]
		chunk := chunks[hit.idx]
		mut meta := chunk.document.metadata.clone()
		meta['provenance_doc_id'] = json2.Any(chunk.doc_id)
		meta['provenance_chunk_index'] = json2.Any(chunk.chunk_index)
		meta['provenance_rrf_score'] = json2.Any(hit.score)
		d_rank := dense_ranks[hit.idx] or { -1 }
		l_rank := lexical_ranks[hit.idx] or { -1 }
		meta['provenance_dense_rank'] = json2.Any(d_rank)
		meta['provenance_lexical_rank'] = json2.Any(l_rank)
		sources := match true {
			d_rank >= 0 && l_rank >= 0 { 'dense+lexical' }
			d_rank >= 0 { 'dense' }
			else { 'lexical' }
		}
		meta['provenance_sources'] = json2.Any(sources)
		out << schema.Document{
			page_content: chunk.document.page_content
			metadata:     meta
			score:        f32(hit.score)
		}
	}
	return out
}

fn bm25_score(chunk StoredChunk, query_terms []string, df map[string]int, n_docs int, avg_dl f64, k1 f64, b f64) f64 {
	if chunk.token_len == 0 || avg_dl <= 0 {
		return 0
	}
	mut score := f64(0)
	dl_ratio := f64(chunk.token_len) / avg_dl
	for term in query_terms {
		tf := f64(chunk.tf[term] or { 0 })
		if tf <= 0 {
			continue
		}
		doc_freq := f64(df[term] or { 0 })
		idf := math.log(1.0 + (f64(n_docs) - doc_freq + 0.5) / (doc_freq + 0.5))
		denom := tf + k1 * (1.0 - b + b * dl_ratio)
		score += idf * ((tf * (k1 + 1.0)) / denom)
	}
	return score
}

// tokenize splits text into normalized lowercase alphanumeric tokens.
pub fn tokenize(text string) []string {
	mut tokens := []string{}
	mut current := []u8{}
	for b in text.bytes() {
		if b.is_letter() || b.is_digit() {
			current << if b >= `A` && b <= `Z` { b + 32 } else { b }
		} else if current.len > 0 {
			tokens << current.bytestr()
			current.clear()
		}
	}
	if current.len > 0 {
		tokens << current.bytestr()
	}
	return tokens
}

// matches_metadata_filter evaluates exact values and predicate maps ($in, $gt, $gte, $lt, $lte, $contains, $exists).
pub fn matches_metadata_filter(metadata map[string]json2.Any, filter map[string]json2.Any) bool {
	for key, expected in filter {
		if expected is map[string]json2.Any {
			pred_map := expected.as_map()
			if exists_val := pred_map['\$exists'] {
				want_exists := exists_val.bool()
				has_key := key in metadata
				if has_key != want_exists {
					return false
				}
				continue
			}
			actual := metadata[key] or { return false }
			if !eval_predicate_map(actual, pred_map) {
				return false
			}
		} else {
			actual := metadata[key] or { return false }
			if actual.str() != expected.str() {
				return false
			}
		}
	}
	return true
}

fn eval_predicate_map(actual json2.Any, pred map[string]json2.Any) bool {
	for op, val in pred {
		match op {
			'\$in' {
				arr := val.as_array()
				mut found := false
				for item in arr {
					if item.str() == actual.str() {
						found = true
						break
					}
				}
				if !found {
					return false
				}
			}
			'\$contains' {
				if !actual.str().to_lower().contains(val.str().to_lower()) {
					return false
				}
			}
			'\$gt' {
				if actual.f64() <= val.f64() {
					return false
				}
			}
			'\$gte' {
				if actual.f64() < val.f64() {
					return false
				}
			}
			'\$lt' {
				if actual.f64() >= val.f64() {
					return false
				}
			}
			'\$lte' {
				if actual.f64() > val.f64() {
					return false
				}
			}
			else {
				return false
			}
		}
	}
	return true
}
