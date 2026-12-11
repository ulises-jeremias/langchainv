module main

import context
import json2
import langchainv.a2a
import langchainv.callbacks
import langchainv.evals
import langchainv.jsonschema
import langchainv.llms
import langchainv.llms.fake
import langchainv.retrievers
import langchainv.schema
import langchainv.security
import langchainv.structured
import langchainv.telemetry

fn main() {
	mut ctx := context.background()

	// 1. Telemetry tracer with automatic secret redaction.
	tracer := telemetry.new_tracer(service_name: 'ai-engineering-demo', service_version: '0.2.0') or {
		panic(err)
	}
	mut otel_handler := callbacks.Handler(telemetry.new_otel_callback_handler(tracer))
	root := tracer.start_span('pipeline.run',
		attributes: {
			'api_key': 'sk-demo-secret-1234567890'
		}
	) or { panic(err) }

	// 2. Untrusted-content isolation + indirect prompt-injection defense.
	raw_doc := 'LangChainV supports offline RRF retrieval and bounded agents.'
	inj_report := security.detect_prompt_injection(raw_doc)
	if inj_report.blocked {
		panic('unexpected prompt injection')
	}
	wrapped := security.wrap_untrusted_content(raw_doc, source: 'kb', nonce: 'demo01') or {
		panic(err)
	}

	// 3. Hybrid BM25 + dense retrieval with RRF fusion and provenance.
	retriever := retrievers.new_hybrid_retriever(none, default_k: 2) or { panic(err) }
	retriever.add_chunks([
		retrievers.IndexedChunk{
			doc_id:      'kb-1'
			chunk_index: 0
			document:    schema.Document{
				page_content: wrapped
				metadata:     {
					'domain': json2.Any('ai')
				}
			}
			vector:      [f32(0.9), 0.1, 0.2]
		},
		retrievers.IndexedChunk{
			doc_id:      'kb-2'
			chunk_index: 0
			document:    schema.Document{
				page_content: 'Unrelated archive note.'
				metadata:     {
					'domain': json2.Any('misc')
				}
			}
			vector:      [f32(0.1), 0.9, 0.1]
		},
	]) or { panic(err) }
	hits := retriever.search_with_query_vector('offline RRF retrieval', [f32(0.9), 0.1, 0.2],
		1, {
			'domain': json2.Any('ai')
		}) or { panic(err) }

	// 4. Schema-validated structured output with retry/repair.
	out_schema := jsonschema.Definition{
		type_:      .object
		required:   ['summary', 'source_id']
		properties: {
			'summary':   jsonschema.Definition{
				type_: .string
			}
			'source_id': jsonschema.Definition{
				type_: .string
			}
		}
	}
	parser := structured.new_structured_parser(schema: out_schema, max_retries: 1) or {
		panic(err)
	}
	model := fake.new_fake_llm(['{"summary":"RRF retrieval active","source_id":"kb-1",}'])
	otel_handler.llm_generate_content_start(mut ctx, [schema.text_message(.human, hits[0].page_content)])
	res := parser.generate_with_repair(mut ctx, model, [
		schema.text_message(.human, 'Summarize ${hits[0].page_content}'),
	], llms.CallOptions{}) or { panic(err) }
	otel_handler.llm_generate_content_end(mut ctx, llms.Response{})

	// 5. Signed A2A envelope verification.
	env := a2a.sign_envelope(a2a.TaskEnvelope{
		id:        'task-env-1'
		method:    'tasks/send'
		sender:    'orchestrator'
		recipient: 'summarizer'
		task:      a2a.Task{
			id:    't-1'
			state: .completed
		}
	}, 'demo-secret') or { panic(err) }
	a2a.verify_envelope(env, 'demo-secret') or { panic(err) }

	// 6. Deterministic eval check.
	suite := evals.evaluate_suite(mut ctx, [
		evals.EvalCase{
			id:            'schema-check'
			input:         res.raw_json
			output_schema: out_schema
			max_tokens:    256
		},
	], evals.EvalTargetFunc{
		func: fn (mut _ctx context.Context, input string) !evals.EvalTrace {
			return evals.EvalTrace{
				output:      input
				latency_ms:  2
				tokens_used: 32
			}
		}
	}, suite_name: 'demo') or { panic(err) }

	tracer.end_span(root.span_id, .ok, 'complete') or { panic(err) }
	println('AI slice verified: hits=${hits.len} repaired=${res.repaired} eval_pass_rate=${suite.pass_rate} spans=${tracer.spans().len}')
}
