module retrievers

import context
import json2
import langchainv.schema

struct DeterministicEmbedder {}

fn (_ DeterministicEmbedder) embed_documents(mut _ctx context.Context, texts []string) ![][]f32 {
	mut out := [][]f32{cap: texts.len}
	for t in texts {
		out << embed_text(t)
	}
	return out
}

fn (_ DeterministicEmbedder) embed_query(mut _ctx context.Context, text string) ![]f32 {
	return embed_text(text)
}

fn embed_text(text string) []f32 {
	lower := text.to_lower()
	return [
		if lower.contains('quantum') { f32(1.0) } else { f32(0.05) },
		if lower.contains('tensor') || lower.contains('vtl') { f32(1.0) } else { f32(0.05) },
		if lower.contains('rag') || lower.contains('retrieval') { f32(1.0) } else { f32(0.05) },
	]
}

fn test_hybrid_retriever_rrf_fuses_dense_and_lexical_with_provenance() {
	retriever := new_hybrid_retriever(DeterministicEmbedder{},
		rrf_k:          60.0
		dense_weight:   1.0
		lexical_weight: 1.0
		default_k:      3
	) or { panic(err) }

	mut ctx := context.background()
	docs := [
		schema.Document{
			page_content: 'Quantum error correction with stabilizer codes in VQL.'
			metadata:     {
				'doc_id':      json2.Any('doc-vql')
				'chunk_index': json2.Any(0)
				'year':        json2.Any(2026)
				'domain':      json2.Any('quantum')
			}
		},
		schema.Document{
			page_content: 'Hybrid RAG retrieval combines BM25 and vector similarity.'
			metadata:     {
				'doc_id':      json2.Any('doc-rag')
				'chunk_index': json2.Any(2)
				'year':        json2.Any(2026)
				'domain':      json2.Any('ai')
			}
		},
		schema.Document{
			page_content: 'VTL tensor operations and autograd for scientific computing.'
			metadata:     {
				'doc_id':      json2.Any('doc-vtl')
				'chunk_index': json2.Any(1)
				'year':        json2.Any(2025)
				'domain':      json2.Any('tensors')
			}
		},
	]
	retriever.add_documents(mut ctx, docs) or { panic(err) }

	hits := retriever.get_relevant_documents(mut ctx, 'hybrid rag retrieval', schema.RetrievalOptions{
		k:      2
		filter: {
			'year': json2.Any({
				'\$gte': json2.Any(2026)
			})
		}
	}) or { panic(err) }

	assert hits.len == 2
	assert hits[0].metadata['provenance_doc_id']!.str() == 'doc-rag'
	assert hits[0].metadata['provenance_chunk_index']!.int() == 2
	assert hits[0].metadata['provenance_sources']!.str() == 'dense+lexical'
	assert hits[0].score > hits[1].score
}

fn test_hybrid_retriever_rejects_invalid_config_and_capacity_overflow() {
	new_hybrid_retriever(none, rrf_k: 0) or {
		assert err.msg().contains('rrf_k')
		return
	}
	assert false, 'expected non-positive rrf_k to fail'
}

fn test_hybrid_retriever_enforces_max_chunks_and_metadata_in_filter() {
	retriever := new_hybrid_retriever(none, max_chunks: 2) or { panic(err) }
	mut ctx := context.background()
	retriever.add_chunks([
		IndexedChunk{
			doc_id:      'c1'
			chunk_index: 0
			document:    schema.Document{
				page_content: 'alpha beta'
				metadata:     {
					'tag': json2.Any('keep')
				}
			}
		},
		IndexedChunk{
			doc_id:      'c2'
			chunk_index: 1
			document:    schema.Document{
				page_content: 'alpha gamma'
				metadata:     {
					'tag': json2.Any('drop')
				}
			}
		},
	]) or { panic(err) }

	filtered := retriever.get_relevant_documents(mut ctx, 'alpha', schema.RetrievalOptions{
		k:      5
		filter: {
			'tag': json2.Any({
				'\$in': json2.Any([json2.Any('keep')])
			})
		}
	}) or { panic(err) }
	assert filtered.len == 1
	assert filtered[0].metadata['provenance_doc_id']!.str() == 'c1'

	retriever.add_chunks([
		IndexedChunk{
			doc_id:   'c3'
			document: schema.new_document('overflow')
		},
	]) or {
		assert err.msg().contains('max_chunks')
		return
	}
	assert false, 'expected max_chunks overflow to fail'
}
