// Package llamav provides a capability-gated native local inference adapter
// compatible with llama.v CLI and local GGUF HTTP servers without adding VTL to
// LangChainV core dependencies.
module llamav

import context
import json2
import os
import time
import langchainv.callbacks
import langchainv.httputil
import langchainv.llms
import langchainv.schema

const default_base_url = 'http://127.0.0.1:8080'
const default_max_prompt_bytes = 64 * 1024
const default_max_output_bytes = 1024 * 1024
const hard_max_output_bytes = 4 * 1024 * 1024

// TransportMode chooses between an HTTP inference endpoint and a local llama.v binary.
pub enum TransportMode {
	http
	cli
}

// BackendAcceleration identifies the requested compute backend for llama.v.
pub enum BackendAcceleration {
	cpu
	vulkan
	cuda
}

// BackendCapabilities reports explicit hardware maturity and capability flags.
pub struct BackendCapabilities {
pub:
	mode          TransportMode
	acceleration  BackendAcceleration
	supports_gguf bool
	cpu_verified  bool
	maturity_tier string
	model_path    string
}

// Options configures the llama.v / GGUF inference adapter.
@[params]
pub struct Options {
pub:
	mode                 TransportMode       = .http
	acceleration         BackendAcceleration = .cpu
	base_url             string              = default_base_url
	http_client          ?httputil.HTTPClient
	bin_path             string
	model_path           string
	model_name           string = 'llama-local'
	max_prompt_bytes     int    = default_max_prompt_bytes
	max_output_bytes     int    = default_max_output_bytes
	allow_gpu_unverified bool
}

// Client implements llms.Model and llms.CompletionModel for llama.v / GGUF backends.
pub struct Client {
	mode             TransportMode
	acceleration     BackendAcceleration
	base_url         string
	http_client      httputil.HTTPClient
	bin_path         string
	model_path       string
	model_name       string
	max_prompt_bytes int
	max_output_bytes int
pub mut:
	callbacks ?callbacks.Handler
}

// new_client validates adapter configuration, model path, and capability gates.
pub fn new_client(options Options) !Client {
	if options.max_prompt_bytes <= 0 || options.max_prompt_bytes > default_max_prompt_bytes {
		return error('max_prompt_bytes must be between 1 and ${default_max_prompt_bytes}')
	}
	if options.max_output_bytes <= 0 || options.max_output_bytes > hard_max_output_bytes {
		return error('max_output_bytes must be between 1 and ${hard_max_output_bytes}')
	}
	if options.acceleration in [.vulkan, .cuda] && !options.allow_gpu_unverified {
		return error('GPU acceleration (${options.acceleration}) is hardware-unverified locally; pass allow_gpu_unverified: true to opt in explicitly')
	}
	if options.model_path.trim_space() != '' {
		validate_gguf_path(options.model_path)!
	}
	mut resolved_bin := ''
	if options.mode == .cli {
		trimmed_bin := options.bin_path.trim_space()
		if trimmed_bin == '' {
			return error('bin_path is required when TransportMode is .cli')
		}
		if options.model_path.trim_space() == '' {
			return error('model_path (.gguf) is required when TransportMode is .cli')
		}
		resolved_bin = os.find_abs_path_of_executable(trimmed_bin) or {
			return error('llama.v executable `${trimmed_bin}` was not found or is not executable')
		}
	} else {
		httputil.validate_url(options.base_url, '')!
	}
	return Client{
		mode:             options.mode
		acceleration:     options.acceleration
		base_url:         options.base_url.trim_right('/')
		http_client:      options.http_client or { httputil.new_default_client() }
		bin_path:         resolved_bin
		model_path:       options.model_path.trim_space()
		model_name:       if options.model_name.trim_space() == '' {
			'llama-local'
		} else {
			options.model_name.trim_space()
		}
		max_prompt_bytes: options.max_prompt_bytes
		max_output_bytes: options.max_output_bytes
	}
}

fn validate_gguf_path(raw_path string) ! {
	trimmed := raw_path.trim_space()
	if trimmed.len == 0 || trimmed.len > 4096 || trimmed.contains('\0') {
		return error('invalid GGUF model path')
	}
	for segment in trimmed.replace('\\', '/').split('/') {
		if segment == '..' {
			return error('GGUF model path must not contain `..` traversal segments')
		}
	}
	if !trimmed.to_lower().ends_with('.gguf') {
		return error('llama.v model_path must reference a .gguf file')
	}
}

// capabilities returns the honest maturity and backend flags for this client.
pub fn (client Client) capabilities() BackendCapabilities {
	tier := if client.acceleration == .cpu { 'verified-cpu' } else { 'hardware-unverified' }
	return BackendCapabilities{
		mode:          client.mode
		acceleration:  client.acceleration
		supports_gguf: true
		cpu_verified:  client.acceleration == .cpu
		maturity_tier: tier
		model_path:    client.model_path
	}
}

// complete generates a completion for a single prompt string.
pub fn (mut client Client) complete(mut ctx context.Context, prompt string, options llms.CallOptions) !string {
	response := client.generate_content(mut ctx, [schema.text_message(.human, prompt)], options)!
	if response.choices.len == 0 {
		return error('llama.v returned no choices')
	}
	return response.choices[0].content
}

// generate_content dispatches chat messages to the configured llama.v HTTP or CLI backend.
pub fn (mut client Client) generate_content(mut ctx context.Context, messages []schema.Message, options llms.CallOptions) !llms.Response {
	options.validate()!
	llms.validate_messages(messages)!
	ctx_err := ctx.err()
	if ctx_err !is none {
		return ctx_err
	}
	if mut handler := client.callbacks {
		handler.llm_generate_content_start(mut ctx, messages)
	}
	response := match client.mode {
		.http {
			client.call_http(mut ctx, messages, options) or {
				if mut handler := client.callbacks {
					handler.llm_error(mut ctx, err)
				}
				return err
			}
		}
		.cli {
			client.call_cli(mut ctx, messages, options) or {
				if mut handler := client.callbacks {
					handler.llm_error(mut ctx, err)
				}
				return err
			}
		}
	}
	if mut handler := client.callbacks {
		handler.llm_generate_content_end(mut ctx, response)
	}
	return response
}

fn (client Client) call_http(mut ctx context.Context, messages []schema.Message, options llms.CallOptions) !llms.Response {
	mut encoded_messages := []json2.Any{cap: messages.len}
	mut total_bytes := 0
	for msg in messages {
		text := msg.text()
		total_bytes += text.len
		if total_bytes > client.max_prompt_bytes {
			return error('prompt exceeds ${client.max_prompt_bytes} bytes')
		}
		role := match msg.role {
			.system { 'system' }
			.human { 'user' }
			.ai { 'assistant' }
			.tool { 'tool' }
			.generic { 'user' }
		}
		mut obj := map[string]json2.Any{}
		obj['role'] = json2.Any(role)
		obj['content'] = json2.Any(text)
		encoded_messages << json2.Any(obj)
	}
	mut payload := map[string]json2.Any{}
	payload['model'] = json2.Any(if options.model != '' { options.model } else { client.model_name })
	payload['messages'] = json2.Any(encoded_messages)
	if options.max_tokens > 0 {
		payload['max_tokens'] = json2.Any(options.max_tokens)
	}
	if options.temperature > 0 {
		payload['temperature'] = json2.Any(options.temperature)
	}
	if options.seed != none {
		if s := options.seed {
			payload['seed'] = json2.Any(s)
		}
	}
	streaming := options.streaming_func != none
	if streaming {
		payload['stream'] = json2.Any(true)
	}
	req := httputil.Request{
		method:  .post
		url:     '${client.base_url}/v1/chat/completions'
		headers: {
			'Content-Type': 'application/json'
		}
		body:    json2.encode(json2.Any(payload), json2.EncoderOptions{})
	}
	resp := client.http_client.do(mut ctx, req)!
	if resp.status_code < 200 || resp.status_code >= 300 {
		return error('llama.v HTTP error ${resp.status_code}')
	}
	if resp.body.len > client.max_output_bytes {
		return error('llama.v response exceeds ${client.max_output_bytes} bytes')
	}
	if stream_fn := options.streaming_func {
		return parse_streaming_http_body(mut ctx, resp.body, stream_fn)
	}
	return parse_http_json_response(resp.body)
}

fn parse_streaming_http_body(mut ctx context.Context, body string, stream_fn llms.StreamFunc) !llms.Response {
	if body.trim_space().starts_with('{') {
		resp := parse_http_json_response(body)!
		if resp.choices.len > 0 && resp.choices[0].content != '' {
			stream_fn(mut ctx, resp.choices[0].content.bytes())!
		}
		return resp
	}
	mut parser := llms.new_stream_chunk_parser(.sse, default_max_output_bytes)!
	mut events := parser.push(body.bytes())!
	events << parser.finish()!
	mut combined := ''
	mut finish_reason := 'stop'
	for ev in events {
		match ev.kind {
			.token {
				if ev.text != '' {
					stream_fn(mut ctx, ev.text.bytes())!
					combined += ev.text
				}
			}
			.done {
				if ev.finish_reason != '' {
					finish_reason = ev.finish_reason
				}
			}
			.error {
				return error('llama.v stream error: ${ev.text}')
			}
			else {}
		}
	}
	return llms.Response{
		choices: [llms.Choice{
			content:     combined
			stop_reason: finish_reason
		}]
	}
}

fn parse_http_json_response(body string) !llms.Response {
	decoded := json2.decode[json2.Any](body, json2.DecoderOptions{}) or {
		return error('invalid llama.v JSON response: ${err.msg()}')
	}
	root := decoded.as_map()
	choices_raw := (root['choices'] or { return error('llama.v response missing choices') }).as_array()
	if choices_raw.len == 0 {
		return error('llama.v returned empty choices')
	}
	first := choices_raw[0].as_map()
	msg := (first['message'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	content := if c := msg['content'] {
		c.str()
	} else if t := first['text'] {
		t.str()
	} else {
		''
	}
	finish_reason := (first['finish_reason'] or { json2.Any('stop') }).str()
	mut usage := llms.Usage{}
	if u_val := root['usage'] {
		u := u_val.as_map()
		usage = llms.Usage{
			prompt_tokens:     int((u['prompt_tokens'] or { json2.Any(0) }).int())
			completion_tokens: int((u['completion_tokens'] or { json2.Any(0) }).int())
			total_tokens:      int((u['total_tokens'] or { json2.Any(0) }).int())
		}
	}
	return llms.Response{
		choices: [llms.Choice{
			content:     content
			stop_reason: finish_reason
		}]
		usage:   usage
	}
}

fn (client Client) call_cli(mut ctx context.Context, messages []schema.Message, options llms.CallOptions) !llms.Response {
	mut prompt_parts := []string{cap: messages.len}
	for msg in messages {
		prompt_parts << msg.text()
	}
	prompt := prompt_parts.join('\n')
	if prompt.len > client.max_prompt_bytes {
		return error('prompt exceeds ${client.max_prompt_bytes} bytes')
	}
	if prompt.contains('\0') {
		return error('prompt must not contain NUL bytes')
	}
	mut args := ['-m', client.model_path, '-p', prompt]
	if options.max_tokens > 0 {
		args << ['-n', '${options.max_tokens}']
	}
	if options.temperature > 0 {
		args << ['--temp', '${options.temperature}']
	}
	if client.acceleration == .cpu {
		args << ['--device', 'cpu']
	}
	mut proc := os.new_process(client.bin_path)
	proc.set_args(args)
	proc.use_pgroup = true
	proc.set_redirect_stdio()
	proc.run()
	if proc.err != '' {
		proc.close()
		return error('could not start llama.v process')
	}
	mut stdout := ''
	for proc.is_alive() {
		ctx_err := ctx.err()
		if ctx_err !is none {
			proc.signal_pgkill()
			proc.wait()
			proc.close()
			return ctx_err
		}
		if chunk := proc.pipe_read(.stdout) {
			if stdout.len + chunk.len > client.max_output_bytes {
				proc.signal_pgkill()
				proc.wait()
				proc.close()
				return error('llama.v CLI output exceeds ${client.max_output_bytes} bytes')
			}
			stdout += chunk
		}
		time.sleep(5 * time.millisecond)
	}
	proc.wait()
	for {
		chunk := proc.pipe_read(.stdout) or { break }
		if stdout.len + chunk.len > client.max_output_bytes {
			proc.close()
			return error('llama.v CLI output exceeds ${client.max_output_bytes} bytes')
		}
		stdout += chunk
	}
	code := proc.code
	proc.close()
	if code != 0 {
		return error('llama.v process exited with status ${code}')
	}
	if stream_fn := options.streaming_func {
		stream_fn(mut ctx, stdout.bytes())!
	}
	return llms.Response{
		choices: [llms.Choice{
			content:     stdout.trim_space()
			stop_reason: 'stop'
		}]
	}
}
