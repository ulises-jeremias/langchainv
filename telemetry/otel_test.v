module telemetry

import context
import json2
import langchainv.callbacks
import langchainv.llms
import langchainv.schema

fn test_otel_tracer_redacts_secrets_and_exports_otlp_json() {
	tracer := new_tracer(service_name: 'lc-eval', service_version: '0.2.0') or { panic(err) }
	root := tracer.start_span('agent.run',
		attributes: {
			'api_key': 'super-secret-key'
			'query':   'Bearer jwt-token-123456'
		}
	) or { panic(err) }
	child := tracer.start_span('llm.call',
		trace_id:       root.trace_id
		parent_span_id: root.span_id
		kind:           .client
	) or { panic(err) }
	tracer.add_event(child.span_id, 'http.header', {
		'note': 'key sk-secret1234567890 -----BEGIN PRIVATE KEY-----\nSECRETKEYDATA\n-----END PRIVATE KEY-----'
	}) or { panic(err) }
	tracer.end_span(child.span_id, .ok, '') or { panic(err) }
	tracer.end_span(root.span_id, .ok, 'done with sk-secret1234567890') or { panic(err) }

	exported := tracer.export_otlp_json()
	assert !exported.contains('super-secret-key')
	assert !exported.contains('jwt-token-123456')
	assert !exported.contains('sk-secret1234567890')
	assert !exported.contains('SECRETKEYDATA')
	assert !exported.contains('END PRIVATE KEY')
	assert exported.contains('[REDACTED]')
	assert exported.contains('[REDACTED_PRIVATE_KEY]')

	decoded := (json2.decode[json2.Any](exported, json2.DecoderOptions{}) or { panic(err) }).as_map()
	rs := decoded['resourceSpans']!.as_array()
	assert rs.len == 1
	spans := rs[0].as_map()['scopeSpans']!.as_array()[0].as_map()['spans']!.as_array()
	assert spans.len == 2
}

fn test_otel_callback_handler_records_llm_and_tool_spans() {
	tracer := new_tracer() or { panic(err) }
	mut handler := callbacks.Handler(new_otel_callback_handler(tracer))
	mut ctx := context.background()

	handler.llm_generate_content_start(mut ctx, [schema.text_message(.human, 'hi')])
	handler.llm_generate_content_end(mut ctx, llms.Response{
		usage: llms.Usage{
			total_tokens: 15
		}
	})
	handler.tool_start(mut ctx, '{"q":"test"}')
	handler.tool_end(mut ctx, 'ok')

	spans := tracer.spans()
	assert spans.len == 2
	assert spans[0].name == 'llm.generate_content'
	assert spans[0].attributes['llm.usage.total_tokens'] == '15'
	assert spans[1].name == 'tool.call'
}
