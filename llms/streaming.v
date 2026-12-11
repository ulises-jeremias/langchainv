// Stream parsing, SSE/NDJSON chunk decoding, and bounded backpressure helpers.
module llms

import context
import json2
import sync
import langchainv.httputil

const default_stream_max_event_bytes = 1024 * 1024
const default_stream_max_buffered_chunks = 256

// StreamEventKind classifies one decoded streaming delta or control event.
pub enum StreamEventKind {
	token
	reasoning
	tool_call_delta
	done
	error
}

// StreamEvent represents one normalized event parsed from SSE or NDJSON streams.
pub struct StreamEvent {
pub:
	kind           StreamEventKind
	text           string
	reasoning      string
	tool_name      string
	tool_arguments string
	finish_reason  string
	raw            string
}

// StreamFraming selects whether incoming chunks use SSE or newline-delimited JSON.
pub enum StreamFraming {
	sse
	ndjson
}

// StreamChunkParser parses chunked SSE or NDJSON frames across arbitrary byte splits.
pub struct StreamChunkParser {
	framing         StreamFraming
	max_event_bytes int
mut:
	sse_decoder httputil.SSEDecoder
	line_buffer string
}

// new_stream_chunk_parser creates a streaming parser with a bounded event limit.
pub fn new_stream_chunk_parser(framing StreamFraming, max_event_bytes int) !StreamChunkParser {
	limit := if max_event_bytes == 0 { default_stream_max_event_bytes } else { max_event_bytes }
	if limit <= 0 {
		return error('max_event_bytes must be positive')
	}
	return StreamChunkParser{
		framing:         framing
		max_event_bytes: limit
		sse_decoder:     httputil.new_sse_decoder(limit)!
	}
}

// push feeds a raw byte slice and returns any complete normalized stream events.
pub fn (mut parser StreamChunkParser) push(chunk []u8) ![]StreamEvent {
	if chunk.len == 0 {
		return []StreamEvent{}
	}
	return match parser.framing {
		.sse {
			frames := parser.sse_decoder.push(chunk)!
			decode_stream_frames(frames)
		}
		.ndjson {
			parser.push_ndjson(chunk)!
		}
	}
}

// finish flushes any buffered trailing event at EOF.
pub fn (mut parser StreamChunkParser) finish() ![]StreamEvent {
	return match parser.framing {
		.sse {
			frames := parser.sse_decoder.finish()!
			decode_stream_frames(frames)
		}
		.ndjson {
			mut events := []StreamEvent{}
			trimmed := parser.line_buffer.trim_space()
			parser.line_buffer = ''
			if trimmed != '' {
				events << decode_stream_payload(trimmed)!
			}
			events
		}
	}
}

fn (mut parser StreamChunkParser) push_ndjson(chunk []u8) ![]StreamEvent {
	parser.line_buffer += chunk.bytestr()
	mut events := []StreamEvent{}
	for {
		nl := parser.line_buffer.index('\n') or {
			if parser.line_buffer.len > parser.max_event_bytes {
				return error('NDJSON line exceeds ${parser.max_event_bytes} bytes')
			}
			break
		}
		line := parser.line_buffer[..nl].trim_space()
		parser.line_buffer = parser.line_buffer[nl + 1..]
		if line.len > parser.max_event_bytes {
			return error('NDJSON line exceeds ${parser.max_event_bytes} bytes')
		}
		if line != '' {
			events << decode_stream_payload(line)!
		}
	}
	return events
}

fn decode_stream_frames(frames [][]u8) ![]StreamEvent {
	mut events := []StreamEvent{cap: frames.len}
	for frame in frames {
		payload := frame.bytestr().trim_space()
		if payload == '' {
			continue
		}
		events << decode_stream_payload(payload)!
	}
	return events
}

fn decode_stream_payload(payload string) !StreamEvent {
	if payload == '[DONE]' {
		return StreamEvent{
			kind:          .done
			finish_reason: 'stop'
			raw:           payload
		}
	}
	decoded := json2.decode[json2.Any](payload, json2.DecoderOptions{}) or {
		return error('invalid stream JSON payload: ${err.msg()}')
	}
	obj := decoded.as_map()
	if err_val := obj['error'] {
		return StreamEvent{
			kind: .error
			text: err_val.str()
			raw:  payload
		}
	}
	// OpenAI / llamafile / vLLM Chat Completions SSE shape.
	if choices_val := obj['choices'] {
		choices := choices_val.as_array()
		if choices.len > 0 {
			c0 := choices[0].as_map()
			finish := if fr := c0['finish_reason'] {
				if fr is json2.Null { '' } else { fr.str() }
			} else {
				''
			}
			if delta_val := c0['delta'] {
				delta := delta_val.as_map()
				if reasoning := delta['reasoning_content'] {
					rtext := reasoning.str()
					if rtext != '' {
						return StreamEvent{
							kind:          .reasoning
							reasoning:     rtext
							finish_reason: finish
							raw:           payload
						}
					}
				}
				if tc_val := delta['tool_calls'] {
					tcs := tc_val.as_array()
					if tcs.len > 0 {
						tc0 := tcs[0].as_map()
						fn_obj := (tc0['function'] or { json2.Any(map[string]json2.Any{}) }).as_map()
						return StreamEvent{
							kind:           .tool_call_delta
							tool_name:      (fn_obj['name'] or { json2.Any('') }).str()
							tool_arguments: (fn_obj['arguments'] or { json2.Any('') }).str()
							finish_reason:  finish
							raw:            payload
						}
					}
				}
				if content_val := delta['content'] {
					if content_val !is json2.Null {
						return StreamEvent{
							kind:          .token
							text:          content_val.str()
							finish_reason: finish
							raw:           payload
						}
					}
				}
			}
			if finish != '' {
				return StreamEvent{
					kind:          .done
					finish_reason: finish
					raw:           payload
				}
			}
		}
	}
	// Anthropic / generic delta shape.
	if delta_val := obj['delta'] {
		delta := delta_val.as_map()
		if text_val := delta['text'] {
			return StreamEvent{
				kind: .token
				text: text_val.str()
				raw:  payload
			}
		}
		if thinking_val := delta['thinking'] {
			return StreamEvent{
				kind:      .reasoning
				reasoning: thinking_val.str()
				raw:       payload
			}
		}
	}
	// Ollama / llama.v NDJSON shape.
	if done_val := obj['done'] {
		if done_val.bool() {
			return StreamEvent{
				kind:          .done
				finish_reason: 'stop'
				raw:           payload
			}
		}
	}
	if resp_val := obj['response'] {
		return StreamEvent{
			kind: .token
			text: resp_val.str()
			raw:  payload
		}
	}
	if content_val := obj['content'] {
		return StreamEvent{
			kind: .token
			text: content_val.str()
			raw:  payload
		}
	}
	return StreamEvent{
		kind: .token
		raw:  payload
	}
}

// BackpressurePolicy controls behavior when a slow consumer fills the stream queue.
pub enum BackpressurePolicy {
	error_on_full
	drop_oldest
	drop_newest
}

// StreamBufferConfig configures bounded stream buffering and backpressure.
@[params]
pub struct StreamBufferConfig {
pub:
	max_buffered_chunks int                = default_stream_max_buffered_chunks
	policy              BackpressurePolicy = .error_on_full
}

// StreamStats summarizes delivered and dropped chunks for backpressure monitoring.
pub struct StreamStats {
pub:
	emitted_chunks  u64
	dropped_chunks  u64
	bytes_delivered u64
	buffered_len    int
}

@[heap]
struct BackpressureStreamState {
	max_buffered_chunks int
	policy              BackpressurePolicy
mut:
	mutex           sync.Mutex
	queue           [][]u8
	emitted_chunks  u64
	dropped_chunks  u64
	bytes_delivered u64
}

// BackpressureStream is a concurrency-safe bounded stream sink implementing StreamFunc.
pub struct BackpressureStream {
	state &BackpressureStreamState
}

// new_backpressure_stream creates a bounded streaming buffer with the configured policy.
pub fn new_backpressure_stream(config StreamBufferConfig) !BackpressureStream {
	if config.max_buffered_chunks <= 0 {
		return error('max_buffered_chunks must be positive')
	}
	return BackpressureStream{
		state: &BackpressureStreamState{
			max_buffered_chunks: config.max_buffered_chunks
			policy:              config.policy
		}
	}
}

// push_chunk records a raw chunk while enforcing ctx cancellation and queue bounds.
pub fn (stream BackpressureStream) push_chunk(mut ctx context.Context, chunk []u8) ! {
	ctx_err := ctx.err()
	if ctx_err !is none {
		return ctx_err
	}
	mut state := stream.state
	state.mutex.lock()
	defer {
		state.mutex.unlock()
	}
	if state.queue.len >= state.max_buffered_chunks {
		match state.policy {
			.error_on_full {
				state.dropped_chunks++
				return error('stream backpressure limit reached (${state.max_buffered_chunks} chunks)')
			}
			.drop_oldest {
				state.queue.delete(0)
				state.dropped_chunks++
			}
			.drop_newest {
				state.dropped_chunks++
				return
			}
		}
	}
	state.queue << chunk.clone()
	state.emitted_chunks++
	state.bytes_delivered += u64(chunk.len)
}

// drain pops all buffered chunks in FIFO order.
pub fn (stream BackpressureStream) drain() [][]u8 {
	mut state := stream.state
	state.mutex.lock()
	defer {
		state.mutex.unlock()
	}
	out := state.queue.clone()
	state.queue.clear()
	return out
}

// stats returns a snapshot of stream throughput and drop counters.
pub fn (stream BackpressureStream) stats() StreamStats {
	mut state := stream.state
	state.mutex.lock()
	defer {
		state.mutex.unlock()
	}
	return StreamStats{
		emitted_chunks:  state.emitted_chunks
		dropped_chunks:  state.dropped_chunks
		bytes_delivered: state.bytes_delivered
		buffered_len:    state.queue.len
	}
}

// as_stream_func adapts BackpressureStream to llms.StreamFunc.
pub fn (stream BackpressureStream) as_stream_func() StreamFunc {
	return fn [stream] (mut ctx context.Context, chunk []u8) ! {
		stream.push_chunk(mut ctx, chunk)!
	}
}
