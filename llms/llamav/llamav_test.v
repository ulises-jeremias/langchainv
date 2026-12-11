module llamav

import context
import langchainv.httputil
import langchainv.llms
import langchainv.schema

@[heap]
struct MockHTTPState {
mut:
	last_url  string
	last_body string
}

struct MockHTTPClient {
	status int
	body   string
	state  &MockHTTPState = &MockHTTPState{}
}

fn (client MockHTTPClient) do(mut _ctx context.Context, request httputil.Request) !httputil.Response {
	mut s := client.state
	s.last_url = request.url
	s.last_body = request.body
	return httputil.Response{
		status_code: client.status
		body:        client.body
	}
}

fn test_llamav_http_generate_and_capabilities() {
	transport := MockHTTPClient{
		status: 200
		body:   '{"choices":[{"message":{"content":"local gguf ok"},"finish_reason":"stop"}],"usage":{"prompt_tokens":4,"completion_tokens":3,"total_tokens":7}}'
	}
	mut client := new_client(
		mode:        .http
		http_client: httputil.HTTPClient(transport)
		model_path:  '/models/stories260K.gguf'
		model_name:  'stories260K'
	) or { panic(err) }

	caps := client.capabilities()
	assert caps.cpu_verified
	assert caps.supports_gguf
	assert caps.maturity_tier == 'verified-cpu'

	mut ctx := context.background()
	resp := client.generate_content(mut ctx, [schema.text_message(.human, 'hello')],
		llms.CallOptions{
			max_tokens: 16
		}) or { panic(err) }
	assert resp.choices[0].content == 'local gguf ok'
	assert resp.usage.total_tokens == 7
	assert transport.state.last_url == 'http://127.0.0.1:8080/v1/chat/completions'
}

fn test_llamav_http_streaming_sse() {
	transport := MockHTTPClient{
		status: 200
		body:   'data: {"choices":[{"delta":{"content":"V "}}]}\n\ndata: {"choices":[{"delta":{"content":"rocks"}}]}\n\ndata: [DONE]\n\n'
	}
	mut client := new_client(
		mode:        .http
		http_client: httputil.HTTPClient(transport)
	) or { panic(err) }

	mut ctx := context.background()
	stream := llms.new_backpressure_stream(max_buffered_chunks: 16) or { panic(err) }
	resp := client.generate_content(mut ctx, [schema.text_message(.human, 'stream')],
		llms.CallOptions{
			streaming_func: stream.as_stream_func()
		}) or { panic(err) }
	assert resp.choices[0].content == 'V rocks'
	assert stream.drain().len == 2
}

fn test_llamav_rejects_unverified_gpu_without_opt_in() {
	new_client(acceleration: .vulkan) or {
		assert err.msg().contains('hardware-unverified')
		return
	}
	assert false, 'expected GPU backend without opt-in to fail'
}

fn test_llamav_rejects_non_gguf_or_traversal_model_path() {
	new_client(model_path: '/tmp/../etc/passwd.gguf') or {
		assert err.msg().contains('traversal')
		return
	}
	assert false, 'expected path traversal to fail'
}
