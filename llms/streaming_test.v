module llms

import context

fn test_stream_chunk_parser_sse_across_arbitrary_splits() {
	mut parser := new_stream_chunk_parser(.sse, 4096) or { panic(err) }
	raw := 'data: {"choices":[{"delta":{"content":"Hel"}}]}\n\n' +
		'data: {"choices":[{"delta":{"content":"lo"}}]}\n\n' +
		'data: {"choices":[{"delta":{"reasoning_content":"think"}}]}\n\n' +
		'data: [DONE]\n\n'

	mut events := []StreamEvent{}
	mut pos := 0
	for pos < raw.len {
		step := if pos + 7 <= raw.len { 7 } else { raw.len - pos }
		events << parser.push(raw[pos..pos + step].bytes()) or { panic(err) }
		pos += step
	}
	events << parser.finish() or { panic(err) }

	assert events.len == 4
	assert events[0].kind == .token
	assert events[0].text == 'Hel'
	assert events[1].kind == .token
	assert events[1].text == 'lo'
	assert events[2].kind == .reasoning
	assert events[2].reasoning == 'think'
	assert events[3].kind == .done
}

fn test_stream_chunk_parser_ndjson_and_oversized_rejection() {
	mut parser := new_stream_chunk_parser(.ndjson, 64) or { panic(err) }
	events := parser.push('{"response":"abc"}\n{"done":true}\n'.bytes()) or { panic(err) }
	assert events.len == 2
	assert events[0].text == 'abc'
	assert events[1].kind == .done

	parser.push('x'.repeat(80).bytes()) or {
		assert err.msg().contains('exceeds')
		return
	}
	assert false, 'expected oversized NDJSON line to fail'
}

fn test_backpressure_stream_policies_and_cancellation() {
	strict := new_backpressure_stream(max_buffered_chunks: 2, policy: .error_on_full) or {
		panic(err)
	}
	mut ctx := context.background()
	sf := strict.as_stream_func()
	sf(mut ctx, 'a'.bytes()) or { panic(err) }
	sf(mut ctx, 'b'.bytes()) or { panic(err) }
	mut failed := false
	sf(mut ctx, 'c'.bytes()) or {
		failed = true
		assert err.msg().contains('backpressure')
	}
	assert failed
	assert strict.stats().dropped_chunks == 1
	assert strict.drain().len == 2

	ring := new_backpressure_stream(max_buffered_chunks: 2, policy: .drop_oldest) or { panic(err) }
	ring.push_chunk(mut ctx, '1'.bytes()) or { panic(err) }
	ring.push_chunk(mut ctx, '2'.bytes()) or { panic(err) }
	ring.push_chunk(mut ctx, '3'.bytes()) or { panic(err) }
	drained := ring.drain()
	assert drained.len == 2
	assert drained[0].bytestr() == '2'
	assert drained[1].bytestr() == '3'
	assert ring.stats().dropped_chunks == 1

	mut bg := context.background()
	mut cancelled_ctx, cancel := context.with_cancel(mut bg)
	cancel()
	ring.push_chunk(mut cancelled_ctx, '4'.bytes()) or {
		assert cancelled_ctx.err() !is none
		return
	}
	assert false, 'expected cancelled context to reject chunk'
}
