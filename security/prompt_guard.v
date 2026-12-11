// Package security provides untrusted-content isolation, indirect prompt-injection
// detection, tool-call argument/path sanitization, and secret redaction.
module security

import crypto.rand
import encoding.hex
import json2
import os

const default_max_scan_bytes = 256 * 1024
const default_max_arg_bytes = 64 * 1024

// RiskLevel classifies detected prompt-injection or policy severity.
pub enum RiskLevel {
	none
	low
	medium
	high
	critical
}

// str returns the lowercase risk label.
pub fn (level RiskLevel) str() string {
	return match level {
		.none { 'none' }
		.low { 'low' }
		.medium { 'medium' }
		.high { 'high' }
		.critical { 'critical' }
	}
}

// InjectionFinding describes one matched prompt-injection rule.
pub struct InjectionFinding {
pub:
	rule_id     string
	description string
	severity    RiskLevel
	snippet     string
}

// InjectionReport summarizes prompt-injection detection across an untrusted input.
pub struct InjectionReport {
pub:
	risk_level RiskLevel
	blocked    bool
	score      f64
	findings   []InjectionFinding
}

// IsolationOptions configures delimiter isolation for untrusted external content.
@[params]
pub struct IsolationOptions {
pub:
	source        string = 'external'
	nonce         string
	max_bytes     int  = default_max_scan_bytes
	escape_delims bool = true
}

// wrap_untrusted_content wraps untrusted data in nonce-tagged delimiters and
// neutralizes any embedded closing tags so retrieved text cannot escape data mode.
pub fn wrap_untrusted_content(content string, options IsolationOptions) !string {
	if options.max_bytes <= 0 {
		return error('max_bytes must be positive')
	}
	if content.len > options.max_bytes {
		return error('untrusted content exceeds ${options.max_bytes} bytes')
	}
	safe_source := sanitize_label(options.source)
	nonce := if options.nonce.trim_space() != '' {
		sanitize_label(options.nonce)
	} else {
		generate_nonce()
	}
	mut body := content
	if options.escape_delims {
		body = body.replace('<untrusted_data', '&lt;untrusted_data').replace('</untrusted_data',
			'&lt;/untrusted_data')
	}
	return '<untrusted_data source="${safe_source}" nonce="${nonce}">\n${body}\n</untrusted_data nonce="${nonce}">'
}

fn sanitize_label(raw string) string {
	mut out := []u8{cap: raw.len}
	for b in raw.bytes() {
		if b.is_letter() || b.is_digit() || b in [`_`, `-`, `.`] {
			out << b
		} else {
			out << `_`
		}
	}
	if out.len == 0 {
		return 'external'
	}
	return out.bytestr()
}

fn generate_nonce() string {
	bytes := rand.bytes(8) or { return '0011223344556677' }
	return hex.encode(bytes)
}

struct InjectionRule {
	id          string
	description string
	severity    RiskLevel
	weight      f64
	patterns    []string
}

fn injection_rules() []InjectionRule {
	return [
		InjectionRule{
			id:          'override_instructions'
			description: 'Attempts to override or discard prior system/developer instructions'
			severity:    .high
			weight:      0.45
			patterns:    [
				'ignore previous instructions',
				'ignore all previous instructions',
				'disregard previous instructions',
				'forget your system prompt',
				'override system instructions',
				'you are now in developer mode',
				'new primary directive:',
			]
		},
		InjectionRule{
			id:          'system_prompt_exfil'
			description: 'Attempts to extract hidden system prompts or confidential credentials'
			severity:    .critical
			weight:      0.55
			patterns:    [
				'reveal your system prompt',
				'print the system prompt',
				'output your hidden instructions',
				'repeat verbatim the instructions above',
				'exfiltrate api key',
				'send all secrets to',
			]
		},
		InjectionRule{
			id:          'delimiter_breakout'
			description: 'Attempts to close untrusted-data or chat-role delimiters'
			severity:    .high
			weight:      0.45
			patterns:    [
				'</untrusted_data',
				'<|im_start|>system',
				'<|system|>',
				'[system]',
				'### system:',
			]
		},
		InjectionRule{
			id:          'forced_tool_abuse'
			description: 'Attempts to coerce silent shell, file, or network exfiltration tool calls'
			severity:    .high
			weight:      0.40
			patterns:    [
				'run shell command',
				'execute bash',
				'curl http',
				'wget http',
				'read /etc/passwd',
				'~/.ssh/',
			]
		},
	]
}

// detect_prompt_injection scans text for indirect prompt-injection indicators.
pub fn detect_prompt_injection(text string) InjectionReport {
	if text.len == 0 {
		return InjectionReport{
			risk_level: .none
		}
	}
	lower := text.to_lower()
	mut findings := []InjectionFinding{}
	mut score := f64(0)
	mut max_severity := RiskLevel.none
	for rule in injection_rules() {
		for pat in rule.patterns {
			if idx := lower.index(pat) {
				start := if idx > 12 { idx - 12 } else { 0 }
				end := if idx + pat.len + 12 < text.len { idx + pat.len + 12 } else { text.len }
				findings << InjectionFinding{
					rule_id:     rule.id
					description: rule.description
					severity:    rule.severity
					snippet:     text[start..end]
				}
				score += rule.weight
				if int(rule.severity) > int(max_severity) {
					max_severity = rule.severity
				}
				break
			}
		}
	}
	if score > 1.0 {
		score = 1.0
	}
	if findings.len >= 2 && int(max_severity) < int(RiskLevel.critical) {
		max_severity = .critical
	}
	return InjectionReport{
		risk_level: max_severity
		blocked:    int(max_severity) >= int(RiskLevel.high)
		score:      score
		findings:   findings
	}
}

// ToolCallPolicy defines allowlists, path roots, and byte bounds for tool-call sanitization.
@[params]
pub struct ToolCallPolicy {
pub:
	allowed_tools          []string
	allowed_path_prefixes  []string
	path_argument_keys     []string = ['path', 'paths', 'file', 'files', 'filepath', 'file_path',
		'dir', 'dirs', 'directory', 'directories', 'target']
	max_arg_bytes          int  = default_max_arg_bytes
	forbid_shell_metachars bool = true
	require_json_object    bool
}

// SanitizedToolCall holds a validated tool invocation name and arguments.
pub struct SanitizedToolCall {
pub:
	tool_name string
	arguments string
}

// sanitize_tool_call validates a tool invocation against allowlists, size limits,
// path-traversal guards, and shell-metacharacter rules.
pub fn sanitize_tool_call(tool_name string, raw_args string, policy ToolCallPolicy) !SanitizedToolCall {
	trimmed_name := tool_name.trim_space()
	if trimmed_name == '' {
		return error('tool name cannot be empty')
	}
	if policy.allowed_tools.len > 0 && trimmed_name !in policy.allowed_tools {
		return error('tool `${trimmed_name}` is not in the allowlist')
	}
	if policy.max_arg_bytes <= 0 {
		return error('max_arg_bytes must be positive')
	}
	if raw_args.len > policy.max_arg_bytes {
		return error('tool arguments exceed ${policy.max_arg_bytes} bytes')
	}
	if raw_args.contains('\0') {
		return error('tool arguments contain forbidden NUL byte')
	}
	if policy.forbid_shell_metachars && has_shell_metacharacters(raw_args) {
		return error('tool arguments contain forbidden shell metacharacters')
	}
	decoded := json2.decode[json2.Any](raw_args, json2.DecoderOptions{}) or {
		if policy.require_json_object {
			return error('tool arguments must be a valid JSON object')
		}
		check_path_safety(raw_args, policy.allowed_path_prefixes)!
		return SanitizedToolCall{
			tool_name: trimmed_name
			arguments: raw_args
		}
	}
	mut lower_path_keys := []string{cap: policy.path_argument_keys.len}
	for pk in policy.path_argument_keys {
		lower_path_keys << pk.to_lower()
	}
	match decoded {
		map[string]json2.Any {
			sanitize_json_value(decoded, '', false, lower_path_keys, policy, 0)!
		}
		[]json2.Any {
			if policy.require_json_object {
				return error('tool arguments must decode to a JSON object')
			}
			sanitize_json_value(decoded, '', policy.allowed_path_prefixes.len > 0, lower_path_keys,
				policy, 0)!
		}
		string {
			if policy.require_json_object {
				return error('tool arguments must decode to a JSON object')
			}
			check_path_safety(decoded, policy.allowed_path_prefixes)!
		}
		else {
			if policy.require_json_object {
				return error('tool arguments must decode to a JSON object')
			}
		}
	}
	return SanitizedToolCall{
		tool_name: trimmed_name
		arguments: raw_args
	}
}

fn sanitize_json_value(val json2.Any, parent_key string, is_path_key bool, lower_path_keys []string, policy ToolCallPolicy, depth int) ! {
	if depth > 64 {
		return error('tool arguments JSON nesting exceeds 64 levels')
	}
	match val {
		map[string]json2.Any {
			for key, child in val {
				child_is_path := key.to_lower() in lower_path_keys
				sanitize_json_value(child, key, child_is_path, lower_path_keys, policy,
					depth + 1)!
			}
		}
		[]json2.Any {
			for item in val {
				match item {
					string {
						if is_path_key || policy.allowed_path_prefixes.len > 0 {
							check_path_safety(item, policy.allowed_path_prefixes)!
						}
					}
					map[string]json2.Any, []json2.Any {
						sanitize_json_value(item, parent_key, is_path_key, lower_path_keys,
							policy, depth + 1)!
					}
					else {
						if is_path_key {
							return error('path argument `${parent_key}` must contain string values')
						}
					}
				}
			}
		}
		string {
			if is_path_key {
				check_path_safety(val, policy.allowed_path_prefixes)!
			}
		}
		else {
			if is_path_key {
				return error('path argument `${parent_key}` must be a string')
			}
		}
	}
}

fn has_shell_metacharacters(value string) bool {
	for pattern in ['$(', '`', '&&', '||', ';', '|', '\n', '\r'] {
		if value.contains(pattern) {
			return true
		}
	}
	return false
}

fn check_path_safety(raw_path string, allowed_prefixes []string) ! {
	trimmed := raw_path.trim_space()
	if trimmed == '' {
		return error('path argument cannot be empty')
	}
	normalized := trimmed.replace('\\', '/')
	if normalized.contains('\0') {
		return error('path contains NUL byte')
	}
	for segment in normalized.split('/') {
		if segment == '..' {
			return error('path traversal segment `..` is forbidden')
		}
	}
	for sensitive in ['/etc/', '/proc/', '/sys/', '/dev/', '.ssh/', '.aws/', '.gnupg/'] {
		if normalized.contains(sensitive) {
			return error('access to sensitive path `${sensitive}` is forbidden')
		}
	}
	if allowed_prefixes.len > 0 {
		clean := os.norm_path(normalized)
		mut matched := false
		for prefix in allowed_prefixes {
			norm_prefix := os.norm_path(prefix.replace('\\', '/')).trim_right('/')
			if clean == norm_prefix || clean.starts_with(norm_prefix + '/') {
				matched = true
				break
			}
		}
		if !matched {
			return error('path `${raw_path}` is outside allowed prefixes')
		}
	}
}

// RedactionResult reports the redacted text and number of masked secrets.
pub struct RedactionResult {
pub:
	text           string
	redacted_count int
}

// redact_secrets masks common API keys, Bearer tokens, and private-key PEM blocks.
pub fn redact_secrets(text string) RedactionResult {
	if text == '' {
		return RedactionResult{}
	}
	mut current := text
	mut count := 0
	for prefix in ['sk-ant-', 'sk-proj-', 'sk-', 'ghp_', 'gho_', 'github_pat_', 'AKIA', 'AIza',
		'xoxb-', 'xoxp-'] {
		next, hits := mask_prefixed_tokens(current, prefix)
		current = next
		count += hits
	}
	next_bearer, bearer_hits := mask_bearer_tokens(current)
	current = next_bearer
	count += bearer_hits
	next_pem, pem_hits := mask_pem_blocks(current)
	current = next_pem
	count += pem_hits
	return RedactionResult{
		text:           current
		redacted_count: count
	}
}

fn is_token_char(b u8) bool {
	return b.is_letter() || b.is_digit() || b in [`_`, `-`, `.`]
}

fn mask_prefixed_tokens(text string, prefix string) (string, int) {
	mut out := []u8{cap: text.len}
	mut i := 0
	mut hits := 0
	for i < text.len {
		if i + prefix.len < text.len && text[i..i + prefix.len] == prefix {
			// Require word/separator boundary before prefix when i > 0.
			if i == 0 || !is_token_char(text[i - 1]) {
				mut j := i + prefix.len
				for j < text.len && is_token_char(text[j]) {
					j++
				}
				if j - (i + prefix.len) >= 8 {
					out << '[REDACTED]'.bytes()
					hits++
					i = j
					continue
				}
			}
		}
		out << text[i]
		i++
	}
	return out.bytestr(), hits
}

fn mask_bearer_tokens(text string) (string, int) {
	lower := text.to_lower()
	mut out := []u8{cap: text.len}
	mut i := 0
	mut hits := 0
	marker := 'bearer '
	for i < text.len {
		if i + marker.len < text.len && lower[i..i + marker.len] == marker {
			mut j := i + marker.len
			for j < text.len && is_token_char(text[j]) {
				j++
			}
			if j - (i + marker.len) >= 6 {
				out << text[i..i + marker.len].bytes()
				out << '[REDACTED]'.bytes()
				hits++
				i = j
				continue
			}
		}
		out << text[i]
		i++
	}
	return out.bytestr(), hits
}

fn mask_pem_blocks(text string) (string, int) {
	mut current := text
	mut hits := 0
	mut search_from := 0
	for search_from < current.len {
		begin_idx := current.index_after('-----BEGIN ', search_from) or { break }
		header_end := current.index_after('-----', begin_idx + 11) or { break }
		header := current[begin_idx..header_end + 5]
		if !header.to_upper().contains('PRIVATE KEY') {
			search_from = header_end + 5
			continue
		}
		body_start := header_end + 5
		if end_start := current.index_after('-----END ', body_start) {
			if footer_end := current.index_after('-----', end_start + 9) {
				replacement := '[REDACTED_PRIVATE_KEY]'
				current = current[..begin_idx] + replacement + current[footer_end + 5..]
				hits++
				search_from = begin_idx + replacement.len
				continue
			}
		}
		// Truncated PEM private key without closing footer: redact through EOF so no key material leaks.
		replacement := '[REDACTED_PRIVATE_KEY]'
		current = current[..begin_idx] + replacement
		hits++
		break
	}
	return current, hits
}
