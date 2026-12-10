// Package chains maps a bounded batch of documents through an LLM chain.
module chains

import context
import json2
import sync
import ulises_jeremias.langchainv.schema

const max_document_map_concurrency = 5

struct DocumentMapResult {
	outputs map[string]json2.Any
}

struct DocumentMapOutcome {
	outputs       map[string]json2.Any
	error_message string
}

fn run_document_map(mut ctx context.Context, chain LLMChain, inputs map[string]json2.Any,
	input_key string, document_variable string, document schema.Document) !map[string]json2.Any {
	ctx_error := ctx.err()
	if ctx_error !is none {
		return ctx_error
	}
	mut map_inputs := copy_chain_values(inputs)
	map_inputs.delete(input_key)
	map_inputs[document_variable] = json2.Any(document.page_content)
	return chain.call(mut ctx, map_inputs)
}

fn map_document_batch(mut ctx context.Context, chain LLMChain, inputs map[string]json2.Any,
	input_key string, document_variable string, documents []schema.Document, first_index int,
	max_concurrency int) ![]DocumentMapResult {
	if max_concurrency == 1 {
		outputs := run_document_map(mut ctx, chain, inputs, input_key, document_variable,
			documents[first_index])!
		ctx_error := ctx.err()
		if ctx_error !is none {
			return ctx_error
		}
		return [DocumentMapResult{
			outputs: outputs
		}]
	}
	mut ctx_error := ctx.err()
	if ctx_error !is none {
		return ctx_error
	}
	batch_count := if documents.len - first_index < max_concurrency {
		documents.len - first_index
	} else {
		max_concurrency
	}
	worker_context := ctx
	outcomes := sync.with_task_group[DocumentMapOutcome](fn [worker_context, chain, inputs, input_key, document_variable, documents, first_index, batch_count] (mut group sync.TaskGroup[DocumentMapOutcome]) ! {
		for offset in 0 .. batch_count {
			document := documents[first_index + offset]
			group.spawn(fn [worker_context, chain, inputs, input_key, document_variable, document] () !DocumentMapOutcome {
				mut active_context := worker_context
				outputs := run_document_map(mut active_context, chain, inputs, input_key,
					document_variable, document) or {
					return DocumentMapOutcome{
						error_message: err.msg()
					}
				}
				return DocumentMapOutcome{
					outputs: outputs
				}
			})!
		}
	})!
	ctx_error = ctx.err()
	if ctx_error !is none {
		return ctx_error
	}
	mut results := []DocumentMapResult{cap: outcomes.len}
	for offset, outcome in outcomes {
		if outcome.error_message != '' {
			return error('document ${first_index + offset} mapping failed: ${outcome.error_message}')
		}
		results << DocumentMapResult{
			outputs: outcome.outputs
		}
	}
	return results
}
