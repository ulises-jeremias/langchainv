// Package structured provides JSON-Schema-validated structured outputs with
// deterministic JSON repair and bounded model retry loops.
module structured

import context
import json2
import langchainv.jsonschema
import langchainv.llms
import langchainv.schema

const default_max_output_bytes = 256 * 1024

// StructuredOutputConfig configures schema enforcement and retry/repair behavior.
@[params]
pub struct StructuredOutputConfig {
pub:
	schema                jsonschema.Definition
	max_retries           int  = 2
	allow_markdown_fences bool = true
	allow_trailing_repair bool = true
	max_output_bytes      int  = default_max_output_bytes
}

// StructuredResult returns the validated JSON AST, raw JSON text, and attempt count.
pub struct StructuredResult {
pub:
	value       json2.Any
	raw_json    string
	attempts    int
	repaired    bool
	total_usage llms.Usage
}

// StructuredParser extracts, optionally repairs, and validates structured model outputs.
pub struct StructuredParser {
pub:
	schema                jsonschema.Definition
	max_retries           int
	allow_markdown_fences bool
	allow_trailing_repair bool
	max_output_bytes      int
}

// new_structured_parser validates the schema definition and constructs a parser.
pub fn new_structured_parser(config StructuredOutputConfig) !StructuredParser {
	if config.max_retries < 0 || config.max_retries > 10 {
		return error('max_retries must be between 0 and 10')
	}
	if config.max_output_bytes <= 0 {
		return error('max_output_bytes must be positive')
	}
	config.schema.validate()!
	return StructuredParser{
		schema:                config.schema
		max_retries:           config.max_retries
		allow_markdown_fences: config.allow_markdown_fences
		allow_trailing_repair: config.allow_trailing_repair
		max_output_bytes:      config.max_output_bytes
	}
}

// format_instructions renders the JSON Schema instructions for prompting a model.
pub fn (parser StructuredParser) format_instructions() !string {
	encoded := parser.schema.encode()!
	return 'Respond with valid JSON matching this JSON Schema (no extra commentary):\n${encoded}'
}

// extract_json_candidate isolates the JSON payload from markdown fences or surrounding prose.
pub fn (parser StructuredParser) extract_json_candidate(raw string) !string {
	if raw.len > parser.max_output_bytes {
		return error('structured output exceeds ${parser.max_output_bytes} bytes')
	}
	mut text := raw.trim_space()
	if text == '' {
		return error('structured output is empty')
	}
	if parser.allow_markdown_fences {
		if idx := text.index('```json') {
			after := text[idx + 7..]
			if end_idx := after.index('```') {
				text = after[..end_idx].trim_space()
			}
		} else if idx := text.index('```') {
			after := text[idx + 3..]
			if end_idx := after.index('```') {
				text = after[..end_idx].trim_space()
			}
		}
	}
	if text.starts_with('{') || text.starts_with('[') {
		if balanced := slice_balanced_json(text) {
			return balanced
		}
		return text
	}
	obj_idx := text.index('{') or { -1 }
	arr_idx := text.index('[') or { -1 }
	start_idx := if obj_idx >= 0 && arr_idx >= 0 {
		if obj_idx < arr_idx { obj_idx } else { arr_idx }
	} else if obj_idx >= 0 {
		obj_idx
	} else {
		arr_idx
	}
	if start_idx < 0 {
		return error('no JSON object or array found in output')
	}
	sliced := slice_balanced_json(text[start_idx..]) or { text[start_idx..] }
	return sliced
}

fn slice_balanced_json(text string) ?string {
	if text.len == 0 || text[0] !in [`{`, `[`] {
		return none
	}
	mut depth := 0
	mut in_string := false
	mut escaped := false
	for i, b in text.bytes() {
		if in_string {
			if escaped {
				escaped = false
			} else if b == `\\` {
				escaped = true
			} else if b == `"` {
				in_string = false
			}
			continue
		}
		if b == `"` {
			in_string = true
		} else if b in [`{`, `[`] {
			depth++
		} else if b in [`}`, `]`] {
			depth--
			if depth == 0 {
				return text[..i + 1]
			}
		}
	}
	return none
}

// repair_json_syntax removes trailing commas before closing braces/brackets outside strings.
pub fn repair_json_syntax(candidate string) string {
	bytes := candidate.bytes()
	mut out := []u8{cap: bytes.len}
	mut in_string := false
	mut escaped := false
	for i := 0; i < bytes.len; i++ {
		b := bytes[i]
		if in_string {
			out << b
			if escaped {
				escaped = false
			} else if b == `\\` {
				escaped = true
			} else if b == `"` {
				in_string = false
			}
			continue
		}
		if b == `"` {
			in_string = true
			out << b
			continue
		}
		if b == `,` {
			mut j := i + 1
			for j < bytes.len && bytes[j] in [` `, `\t`, `\r`, `\n`] {
				j++
			}
			if j < bytes.len && bytes[j] in [`}`, `]`] {
				continue
			}
		}
		out << b
	}
	return out.bytestr()
}

// parse_and_validate extracts, optionally repairs, decodes, and schema-validates JSON output.
pub fn (parser StructuredParser) parse_and_validate(raw string) !StructuredResult {
	candidate := parser.extract_json_candidate(raw)!
	mut json_text := candidate
	mut repaired := false
	decoded := json2.decode[json2.Any](json_text, json2.DecoderOptions{}) or {
		if !parser.allow_trailing_repair {
			return error('invalid JSON output: ${err.msg()}')
		}
		fixed := repair_json_syntax(candidate)
		if fixed == candidate {
			return error('invalid JSON output: ${err.msg()}')
		}
		repaired_val := json2.decode[json2.Any](fixed, json2.DecoderOptions{}) or {
			return error('invalid JSON output even after syntax repair: ${err.msg()}')
		}
		json_text = fixed
		repaired = true
		repaired_val
	}
	parser.schema.validate_instance(decoded)!
	return StructuredResult{
		value:    decoded
		raw_json: json_text
		attempts: 1
		repaired: repaired
	}
}

// parse_typed validates output against the configured JSON Schema and decodes it as T.
pub fn (parser StructuredParser) parse_typed[T](raw string) !T {
	res := parser.parse_and_validate(raw)!
	return json2.decode[T](res.raw_json, json2.DecoderOptions{}) or {
		return error('could not decode validated JSON into target type: ${err.msg()}')
	}
}

// generate_with_repair invokes a model with JSON mode and retries with validation errors
// when parse or schema validation fails.
pub fn (parser StructuredParser) generate_with_repair(mut ctx context.Context, model llms.Model, messages []schema.Message, options llms.CallOptions) !StructuredResult {
	llms.validate_messages(messages)!
	mut conversation := messages.clone()
	mut req_opts := options
	req_opts.json_mode = true

	mut prompt_tokens := 0
	mut completion_tokens := 0
	mut total_tokens := 0
	mut last_err := ''

	for attempt in 0 .. parser.max_retries + 1 {
		ctx_err := ctx.err()
		if ctx_err !is none {
			return ctx_err
		}
		resp := model.generate_content(mut ctx, conversation, req_opts)!
		prompt_tokens += resp.usage.prompt_tokens
		completion_tokens += resp.usage.completion_tokens
		total_tokens += resp.usage.total_tokens
		if resp.choices.len == 0 {
			last_err = 'model returned no choices'
		} else {
			content := resp.choices[0].content
			if parsed := parser.parse_and_validate(content) {
				return StructuredResult{
					value:       parsed.value
					raw_json:    parsed.raw_json
					attempts:    attempt + 1
					repaired:    parsed.repaired
					total_usage: llms.Usage{
						prompt_tokens:     prompt_tokens
						completion_tokens: completion_tokens
						total_tokens:      total_tokens
					}
				}
			} else {
				last_err = err.msg()
				conversation << schema.text_message(.ai, content)
				conversation << schema.text_message(.human, 'Your previous output failed JSON Schema validation: ${last_err}. Return ONLY valid JSON matching the schema.')
				continue
			}
		}
		if attempt < parser.max_retries {
			conversation << schema.text_message(.human, 'Previous response was empty. Return ONLY valid JSON matching the schema.')
		}
	}
	return error('structured output failed after ${parser.max_retries + 1} attempt(s): ${last_err}')
}
